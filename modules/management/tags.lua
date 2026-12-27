return function(shared)
    local mdt = shared.mdt
    local admin = shared.admin
    local validate = shared.validate
    local directory = shared.directory
    local SILENT = shared.SILENT
    local may = shared.may
    local publish = shared.publish
    local locked = shared.locked
    local committed = shared.committed
    local writing = shared.writing
    local commit = shared.commit

    -- ── Tags ─────────────────────────────────────────────────────────────────────────────────────────────
    -- Tag rows change policy (a tag's ACL restricts every record carrying it), so a write must reload the tag
    -- store before it replies. That reload is part of the management capability (`admin.tags.reload`); without
    -- it tag writes are refused rather than left unapplied (README, Foundation requests).

    local function tagsWritable() return admin.tags ~= nil and type(admin.tags.reload) == 'function' end

    local function tagScope(a)
        if a.superadmin then return nil end
        return mdt.granting(a, 'tags.manage')
    end

    ---Whether the actor may edit or delete this tag: it names departments, and the actor manages tags in each.
    local function tagEditable(a, tag, silent)
        if a.superadmin then return true end
        if not tag.departments or #tag.departments == 0 then return false end
        for _, deptId in ipairs(tag.departments) do
            if not may(a, 'tags.manage', deptId, silent) then return false end
        end
        return true
    end

    local function cleanAcl(input)
        if type(input) ~= 'table' then return nil end
        local acl = {
            departments = validate.list(input.departments, 32, function(v)
                local id = validate.int(v, 1)
                return id and directory.get(id) and id or nil
            end),
            roles = validate.list(input.roles, 64, function(v)
                local id = validate.int(v, 1)
                return id and directory.role(id) and id or nil
            end),
            people = validate.list(input.people, 64, validate.citizenid),
            minRank = validate.int(input.minRank, 0, 100000),
        }
        if #acl.departments == 0 then acl.departments = nil end
        if #acl.roles == 0 then acl.roles = nil end
        if #acl.people == 0 then acl.people = nil end
        if not acl.departments and not acl.roles and not acl.people and not acl.minRank then return nil end
        return acl
    end

    mdt.callback('management.tags', { read = true, perm = 'management.view' }, function(a)
        local counts = {}
        -- Global totals include sealed and category-restricted records. Tag visibility alone
        -- does not authorise a viewer to learn that those records exist.
        if a.superadmin then
            for _, row in ipairs(MySQL.query.await('SELECT tag_id, COUNT(*) AS uses FROM blue_mdt_record_tags GROUP BY tag_id') or {}) do
                counts[row.tag_id] = row.uses
            end
        end

        local out = {}
        for _, tag in pairs(mdt.tags.all()) do
            if a.superadmin or mdt.can(a, 'tags.view', { type = 'tag', id = tag.id }, SILENT) then
                local editable = tagsWritable() and tagEditable(a, tag, true)
                out[#out + 1] = {
                    id = tag.id, name = tag.name, colour = tag.colour, description = tag.description, public = tag.public,
                    departments = tag.departments, restricted = tag.acl ~= nil, acl = editable and tag.acl or nil,
                    uses = a.superadmin and (counts[tag.id] or 0) or nil, editable = editable,
                }
            end
        end
        table.sort(out, function(x, y) return x.name:lower() < y.name:lower() end)

        return { tags = out, scope = tagScope(a), superadmin = a.superadmin, writable = tagsWritable() }
    end)

    ---The bound values of a tag row, every position listed: '' stands for NULL (NULLIF in the SQL), so an
    ---omitted description, department list or ACL never shifts the parameters after it.
    ---@return any[]
    local function tagValues(row, last)
        return {
            row.name, row.colour, row.description or '', row.public and 1 or 0,
            row.departments and json.encode(row.departments) or '', row.acl and json.encode(row.acl) or '', last,
        }
    end

    local TAG_INSERT <const> = [[INSERT INTO blue_mdt_tags (name, colour, description, public, departments, acl, created_by)
    VALUES (?, ?, NULLIF(?, ''), ?, NULLIF(?, ''), NULLIF(?, ''), ?)]]
    local TAG_UPDATE <const> = [[UPDATE blue_mdt_tags SET name = ?, colour = ?, description = NULLIF(?, ''), public = ?,
    departments = NULLIF(?, ''), acl = NULLIF(?, '') WHERE id = ?]]

    mdt.callback('management.tags.save', { perm = 'management.view' }, function(a, data)
        local id
        if data.id ~= nil then
            id = validate.int(data.id, 1)
            if not id then return nil, 'bad_request' end
        end

        local tagName = validate.text(data.name, 48)
        local colour = validate.colour(data.colour)
        local description = data.description == nil and '' or validate.text(data.description, 255, true)
        if not tagName or not colour or not description then return nil, 'bad_request' end

        local departments
        if data.departments ~= nil and data.departments ~= false then
            if type(data.departments) ~= 'table' then return nil, 'bad_request' end
            departments = validate.list(data.departments, 32, function(v)
                local deptId = validate.int(v, 1)
                return deptId and directory.get(deptId) and deptId or nil
            end)
            table.sort(departments)
            if #departments == 0 then departments = nil end
        end
        local acl = cleanAcl(data.acl)
        if not tagsWritable() then return nil, 'tags_unavailable' end

        return locked(function()
            -- A tag every department may use belongs to nobody: only super-admins create or edit those.
            if not a.superadmin then
                if not departments then return nil, 'no_permission' end
                for _, deptId in ipairs(departments) do
                    if not may(a, 'tags.manage', deptId) then return nil, 'no_permission' end
                end
            end

            local existing = id and mdt.tags.get(id)
            if id and not existing then return nil, 'not_found' end
            if existing and not tagEditable(a, existing) then return nil, 'no_permission' end

            for otherId, other in pairs(mdt.tags.all()) do
                if otherId ~= id and other.name:lower() == tagName:lower() then return nil, 'name_taken' end
            end

            local after = { name = tagName, colour = colour, description = description ~= '' and description or nil, public = validate.bool(data.public), departments = departments, acl = acl }

            local changes = existing and mdt.audit.diff({ name = existing.name, colour = existing.colour, description = existing.description, public = existing.public, departments = existing.departments, acl = existing.acl }, after)
            if existing and not changes then return committed(a, data, { id = id }, { tags = true }) end

            local saved, failure = writing(a, function()
                local ok, result
                if existing then
                    ok, result = pcall(MySQL.update.await, TAG_UPDATE, tagValues(after, id))
                    if ok and (tonumber(result) or 0) < 1 then return nil, 'not_found' end
                else
                    ok, result = pcall(MySQL.insert.await, TAG_INSERT, tagValues(after, a.citizenid))
                    if ok and not result then return nil, 'transaction_failed' end
                    if ok then id = result end
                end
                if not ok then
                    if tostring(result):find('Duplicate entry', 1, true) then return nil, 'name_taken' end
                    error(result, 0)
                end
                admin.departments.committed()
                if not publish({ 'tags' }) then return nil, 'reload_failed' end
                return true
            end)
            if not saved then return nil, failure end

            mdt.audit.log(a, { action = existing and 'management.tag.edit' or 'management.tag.create', record = { type = 'tag', id = id }, details = changes or after })
            mdt.revisions.save(a, 'tag', id, after, { summary = existing and 'Tag changed' or 'Created' })
            return committed(a, data, { id = id }, { tags = true })
        end)
    end)

    mdt.callback('management.tags.delete', { perm = 'management.view' }, function(a, data)
        local id = validate.int(data.id, 1)
        if not id then return nil, 'bad_request' end
        if not tagsWritable() then return nil, 'tags_unavailable' end

        return locked(function()
            local tag = mdt.tags.get(id)
            if not tag then return nil, 'not_found' end
            if not tagEditable(a, tag) then return nil, 'no_permission' end

            local ok, failure = commit(a, {
                { query = 'DELETE FROM blue_mdt_record_tags WHERE tag_id = ?', values = { id } },
                { query = 'DELETE FROM blue_mdt_tags WHERE id = ?', values = { id } },
            }, { 'tags' })
            if not ok then return nil, failure end

            mdt.audit.log(a, { action = 'management.tag.delete', record = { type = 'tag', id = id }, details = { name = tag.name } })

            return committed(a, data, true, { tags = true })
        end)
    end)
end
