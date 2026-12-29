-- The foundation's own permissions, record types and callbacks: the session, references and search,
-- record access/tags/history (generic for every record type), tags, uploads and the tab layout.
local mdt = require 'server.mdt'
local actor = require 'server.core.actor'
-- Core code uses the private docs module; the mdt.docs facade is the narrow module API.
local docs = require 'server.core.docs'

local validate = mdt.validate
local records = mdt.records
local departments = require 'server.core.departments'

mdt.permission('units.view', 'See units', 'See accessible units in your departments.', { default = { police = 0, doj = 0, ems = 0, lawyer = 0 } })

mdt.permission('people.view', 'Look up people', 'Find citizens in pickers, @ mentions and search.', {
    category = 'General', default = { police = 0, doj = 0, ems = 0 },
})
mdt.permission('departments.view', 'See departments', 'Reference departments with # and see their directory.', {
    category = 'General', default = { police = 0, doj = 0, ems = 0, civil = 0 },
})
mdt.permission('tags.view', 'See tags', 'Reference tags with # and see tag details.', {
    category = 'General', default = { police = 0, doj = 0, ems = 0, civil = 0 },
})

---@param raw string?
---@return string
local function fullName(raw)
    local info = validate.json(raw, {})
    return ('%s %s'):format(info.firstname or '', info.lastname or ''):match('^%s*(.-)%s*$')
end

mdt.record('person', {
    label = 'Person',
    permission = 'people',
    -- Ownerless: the People module's writes need a steward department (config/server.lua stewards).
    stewards = mdt.config.stewards and mdt.config.stewards.person or nil,
    prefix = '@',
    icon = 'user',
    colour = '#74c0fc',
    envelope = function(id)
        return MySQL.scalar.await('SELECT citizenid FROM players WHERE citizenid = ?', { id }) and { visibility = 'internal' } or nil
    end,
    -- One query for a page of people instead of one envelope query each.
    envelopes = function(ids)
        local found, out = {}, {}
        for _, row in ipairs(MySQL.query.await('SELECT citizenid FROM players WHERE citizenid IN (?)', { ids }) or {}) do
            found[row.citizenid:lower()] = true -- the column compares without case, like the single lookup
        end
        for _, id in ipairs(ids) do
            if found[id:lower()] then out[id] = { visibility = 'internal' } end
        end
        return out
    end,
    info = function(ids)
        local out = {}
        local rows = MySQL.query.await('SELECT citizenid, charinfo FROM players WHERE citizenid IN (?)', { ids }) or {}

        for _, row in ipairs(rows) do
            local info = validate.json(row.charinfo, {})
            out[row.citizenid] = { title = fullName(row.charinfo), subtitle = info.birthdate and ('DOB %s'):format(info.birthdate) or row.citizenid }
        end

        return out
    end,
    search = function(_, query, limit)
        local like = validate.like(query)
        local rows = MySQL.query.await([[SELECT citizenid, charinfo FROM players
            WHERE citizenid LIKE ? OR CONCAT(JSON_VALUE(charinfo, '$.firstname'), ' ', JSON_VALUE(charinfo, '$.lastname')) LIKE ?
            LIMIT ?]], { like, like, limit }) or {}
        local out = {}

        for i, row in ipairs(rows) do
            out[i] = { id = row.citizenid, title = fullName(row.charinfo), subtitle = row.citizenid }
        end

        return out
    end,
})

mdt.record('department', {
    label = 'Department',
    permission = 'departments',
    prefix = '#',
    icon = 'shield',
    colour = '#ffd43b',
    envelope = function(id)
        return departments.get(tonumber(id)) and { visibility = 'public' } or nil
    end,
    info = function(ids)
        local out = {}

        for _, id in ipairs(ids) do
            local dept = departments.get(tonumber(id))
            if dept then out[id] = { title = dept.name, subtitle = dept.short } end
        end

        return out
    end,
    search = function(_, query, limit)
        local out = {}
        query = query:lower()

        for _, dept in pairs(departments.all()) do
            if #out < limit and (dept.name:lower():find(query, 1, true) or dept.short:lower():find(query, 1, true)) then
                out[#out + 1] = { id = dept.id, title = dept.name, subtitle = dept.short }
            end
        end

        return out
    end,
})

mdt.record('tag', {
    label = 'Tag',
    permission = 'tags',
    prefix = '#',
    icon = 'tag',
    colour = '#e599f7',
    envelope = function(id)
        local tag = mdt.tags.get(tonumber(id))
        if not tag then return nil end

        return { visibility = tag.public and 'public' or (tag.acl and 'restricted' or 'internal'), acl = tag.acl or {} }
    end,
    info = function(ids)
        local out = {}

        for _, id in ipairs(ids) do
            local tag = mdt.tags.get(tonumber(id))
            if tag then out[id] = { title = tag.name, subtitle = tag.description } end
        end

        return out
    end,
    search = function(_, query, limit)
        local out = {}
        query = query:lower()

        for _, tag in pairs(mdt.tags.all()) do
            if #out < limit and tag.name:lower():find(query, 1, true) then out[#out + 1] = { id = tag.id, title = tag.name } end
        end

        return out
    end,
})

local staffTypes <const> = { doj = true, ems = true, civil = true, lawyer = true }

---Everything the NUI needs on open.
---@param a MdtActor
---@return table
local function session(a)
    local granted, own = {}, {}

    for _, perm in ipairs(mdt.permissionList()) do
        local ids = actor.granting(a, perm.name)
        if a.superadmin or #ids > 0 then granted[#granted + 1] = perm.name end
        for _, id in ipairs(ids) do
            if id == a.primary then own[perm.name] = true end
        end
    end

    -- The action catalogue is the union of active departments. Creating a
    -- warrant or sentence also requires the primary department's own grant.
    local personActions = {}
    if a.primary and mdt.access.isSteward('person', a.primary) then
        for _, name in ipairs({ 'warrants.create', 'warrants.request', 'sentences.create',
            'sentences.reduce', 'people.manage', 'people.negotiations' }) do
            if own[name] then personActions[name] = true end
        end
    end

    local mine = {}
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local job = player and player.PlayerData.job
    local onDuty = a.onduty == true and job ~= nil and job.onduty == true and job.name == a.job
        and job.grade ~= nil and job.grade.level == a.grade
    local training = onDuty and mdt.loaded('pd') and mdt.loaded('roster') and mdt.loaded('officer')
        and (a.superadmin or (own['roster.view'] and own['officers.view']) == true)

    for deptId, m in pairs(a.memberships) do
        local dept = departments.get(deptId)

        if dept then
            -- Only the on-duty primary job can open its own service's training files.
            local personnel = training and deptId == a.primary and m.active and m.viaJob == true
            mine[#mine + 1] = {
                id = dept.id, name = dept.name, short = dept.short, colour = dept.colour, logo = dept.logo, type = dept.type,
                active = m.active, rank = mdt.units.rankName(a, deptId), primary = deptId == a.primary,
                onDutyJob = onDuty and m.viaJob == true,
                personnel = personnel and dept.type == 'police' and (a.superadmin or own['pd.view'] == true),
                staffDepartment = personnel and staffTypes[dept.type] == true and (a.superadmin or own['staff.view'] == true),
            }
        end
    end

    local mdtNames, publicNames = require('server.core.api').names()
    local profile = mdt.units.profile(a.citizenid)
    local layout = MySQL.scalar.await('SELECT layout FROM blue_mdt_profiles WHERE citizenid = ?', { a.citizenid })
    local unread = mdt.notify.unread(a)

    MySQL.update('UPDATE blue_mdt_profiles SET last_seen = NOW() WHERE citizenid = ?', { a.citizenid })

    return {
        me = {
            citizenid = a.citizenid, name = a.name, callsign = profile.callsign, photo = profile.photo,
            status = mdt.units.statusOf(a), superadmin = a.superadmin, primary = a.primary, departments = mine,
            personActions = personActions,
            rank = mdt.units.rankName(a, a.primary), onduty = #a.departments > 0, jobOnDuty = a.onduty == true, webDesk = a.webDesk,
            job = a.job, grade = a.grade,
        },
        perms = granted,
        departments = departments.summary(),
        recordTypes = records.typeList(),
        routes = { mdt = mdtNames, public = publicNames },
        modules = mdt.modules or {},
        upload = mdt.upload.capabilities(a),
        browser = require('server.core.browser').status(a),
        config = a.web and {
            primaryColor = GetConvar('ox:primaryColor', 'blue'),
            primaryShade = tonumber(GetConvar('ox:primaryShade', '8')) or 8,
            statuses = mdt.shared.statuses, clock = mdt.shared.clock, dateOrder = mdt.shared.dateOrder,
            callsignLength = mdt.shared.callsign.maxLength,
        } or nil,
        layout = validate.json(layout, nil),
        unread = unread,
        policyGeneration = require('server.core.policy').generation,
        time = os.time(),
    }
end

mdt.callback('mdt.session', { offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a)
    if not mdt.ready then return nil, 'starting' end

    require('server.core.api').setOpen(a.source, 'mdt')

    return session(a)
end)

mdt.callback('mdt.close', { offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a)
    require('server.core.api').setOpen(a.source, nil)
    docs.leaveAll(a.source)
    return true
end)

-- The civilian portal: no department needed. Only public callbacks work in it.
mdt.callback('mdt.publicSession', { public = true, reason = 'Public endpoint; handler restricts data to public records.' }, function(src)
    if not mdt.ready then return nil, 'starting' end

    require('server.core.api').setOpen(src, 'public')

    local _, public = require('server.core.api').names()

    return { routes = { mdt = {}, public = public }, modules = mdt.modules or {}, recordTypes = records.typeList(), time = os.time(), public = true }
end)

mdt.callback('departments.public', { public = true, reason = 'Public endpoint; handler restricts data to public records.' }, function()
    local out = {}

    for _, dept in ipairs(departments.summary()) do
        out[#out + 1] = { id = dept.id, name = dept.name, short = dept.short, colour = dept.colour, logo = dept.logo, type = dept.type }
    end

    return out
end)

mdt.callback('layout.save', { offDuty = true, maxBytes = 8192, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local encoded = json.encode(data.layout or {})
    if #encoded > 8000 then return nil, 'too_large' end

    MySQL.query.await([[INSERT INTO blue_mdt_profiles (citizenid, layout) VALUES (?, ?)
        ON DUPLICATE KEY UPDATE layout = VALUES(layout)]], { a.citizenid, encoded })

    return true
end)

---@param data table
---@return string[]?
local function typeFilter(data)
    if type(data.types) ~= 'table' then return nil end

    return validate.list(data.types, 16, function(v) return records.type(v) and v or nil end)
end

mdt.callback('refs.search', { read = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local query = validate.text(data.query, 64, true) or ''
    local prefix = validate.enum(data.prefix, { ['@'] = true, ['#'] = true })
    local limit = validate.int(data.limit, 1, 30) or 12
    if #query < 1 then return {} end

    local results = mdt.refs.search(a, prefix, query, limit * 2)
    local only = typeFilter(data)

    if only then
        local allowed = {}
        for _, t in ipairs(only) do allowed[t] = true end

        local kept = {}
        for _, r in ipairs(results) do
            if allowed[r.type] then kept[#kept + 1] = r end
        end

        results = kept
    end

    return results
end)

mdt.callback('refs.resolve', { read = true, maxBytes = 12000, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    return mdt.refs.resolve(a, type(data.list) == 'table' and data.list or {})
end)

mdt.callback('refs.publicResolve', { read = true, public = true, maxBytes = 12000, reason = 'Public endpoint; handler restricts data to public records.' }, function(_, data)
    return mdt.refs.resolve(nil, type(data.list) == 'table' and data.list or {})
end)

---@param data table
---@return MdtRecordType? def
---@return string? id
---@return string? docType a document type when `type` named one
local function recordRef(data)
    local id = validate.id(data.id)
    if not id or type(data.type) ~= 'string' then return nil end

    local doc = docs.type(data.type)
    if doc then return records.type(doc.record), id, doc.name end

    return records.type(data.type), id
end

mdt.callback('refs.backlinks', { read = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local def, id = recordRef(data)
    local target = def and { type = def.name, id = id }
    if not def or not mdt.can(a, def.permission .. '.view', target) then return nil, 'restricted' end

    local links = mdt.refs.backlinks(a, def.name, id, docs)
    -- The target may have been sealed while the query waited.
    if not mdt.can(a, def.permission .. '.view', target, { silent = true }) then return nil, 'restricted' end
    return links
end)

mdt.callback('records.access', { read = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local def, id = recordRef(data)
    if not def or not mdt.can(a, def.permission .. '.view', { type = def.name, id = id }) then return nil, 'restricted' end

    local described = mdt.access.describe(def.name, id)
    if not described then return nil, 'not_found' end

    described.rights = mdt.access.accessRights(a, def.name, id)

    return described
end)

mdt.callback('records.setAccess', { custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local def, id = recordRef(data)
    if not def then return nil, 'bad_request' end

    local ok, err = mdt.access.setAccess(a, def.name, id, { visibility = data.visibility, acl = data.acl })
    if not ok then return nil, err end

    -- policy.changed already scheduled the scoped room recheck.
    return mdt.access.describe(def.name, id)
end)

mdt.callback('records.setTags', { custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local def, id = recordRef(data)
    if not def then return nil, 'bad_request' end
    if not mdt.can(a, def.permission .. '.edit', { type = def.name, id = id }) then return nil, 'no_permission' end

    local before = mdt.tags.of(def.name, id)
    local after, err = mdt.tags.set(a, def.name, id, data.tags)
    if not after then return nil, err end
    local changes = mdt.audit.diff({ tags = before }, { tags = after })

    if changes then
        records.forget(def.name, id)
        mdt.audit.log(a, { action = 'record.tags', record = { type = def.name, id = id }, details = changes })
        mdt.revisions.save(a, def.name, id, nil, { summary = 'Tags changed', changes = changes })
    end

    return after
end)

mdt.callback('records.revisions', { read = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local def, id, docType = recordRef(data)
    if docType and not mdt.can(a, docs.type(docType).view, { type = def.name, id = id }) then return nil, 'restricted' end
    if not def or not mdt.can(a, def.permission .. '.view', { type = def.name, id = id }) then return nil, 'restricted' end

    local page = validate.page(data, 20)
    local rows, total = mdt.revisions.list(docType or def.name, id, page)

    if not mdt.can(a, def.permission .. '.view', { type = def.name, id = id }) or docType and not docs.canRead(a, docs.type(docType), id) then return nil, 'restricted' end
    if def.hideRevisions and def.hideRevisions(id) then return nil, 'restricted' end
    return validate.pageResult(rows, total, page)
end)

mdt.callback('records.revision', { read = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local def, id, docType = recordRef(data)
    if docType and not mdt.can(a, docs.type(docType).view, { type = def.name, id = id }) then return nil, 'restricted' end
    local revision = validate.int(data.revision, 1)
    if not def or not revision then return nil, 'bad_request' end
    if not mdt.can(a, def.permission .. '.view', { type = def.name, id = id }) then return nil, 'restricted' end

    local result = mdt.revisions.get(docType or def.name, id, revision)
    if not mdt.can(a, def.permission .. '.view', { type = def.name, id = id }) or docType and not docs.canRead(a, docs.type(docType), id) then return nil, 'restricted' end
    if def.hideRevisions and def.hideRevisions(id) then return nil, 'restricted' end
    return result
end)

mdt.callback('tags.usable', { read = true, perm = 'tags.view' }, function(a)
    return mdt.tags.usable(a)
end)

mdt.callback('tags.list', { read = true, perm = 'tags.view' }, function(a)
    local out = {}
    for _, tag in pairs(mdt.tags.all()) do
        if mdt.can(a, 'tags.view', { type = 'tag', id = tag.id }) then out[#out + 1] = mdt.tags.view(tag) end
    end
    table.sort(out, function(x, y) return x.name < y.name end)
    return out
end)

mdt.callback('upload.capture', { custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local purpose = validate.text(data.purpose, 48)
    if not purpose then return nil, 'bad_request' end

    -- Restore the tablet once the frame is captured, even if storage takes a few seconds.
    local requestId = validate.int(data.requestId, 1, 2147483647)
    local url, err = mdt.upload.capture(a, purpose, function()
        if requestId then mdt.push(a.source, 'upload.captured', { requestId = requestId }) end
    end)
    if not url then return nil, err end

    return { url = url }
end)

mdt.callback('upload.check', { custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(_, data)
    local url = validate.imageUrl(data.url)
    if not url then return nil, 'bad_url' end
    return { url = url }
end)

mdt.callback('units.list', { read = true, perm = 'units.view' }, function(a)
    return mdt.units.visible(a)
end)

mdt.callback('units.setStatus', { offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local value = validate.enum(data.status, mdt.units.STATUSES)
    if not value then return nil, 'bad_request' end
    if #a.departments == 0 and value ~= 'offduty' then return nil, 'off_duty' end

    mdt.units.setStatus(a, value)

    return value
end)
