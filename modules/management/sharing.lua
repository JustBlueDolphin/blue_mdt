return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local directory = shared.directory
    local SCOPE = shared.SCOPE
    local may = shared.may
    local locked = shared.locked
    local committed = shared.committed
    local commit = shared.commit

    -- ── Sharing ──────────────────────────────────────────────────────────────────────────────────────────

    local function shareTypes()
        local out = { { name = '*', label = 'All record types' } }
        for _, def in ipairs(mdt.records.typeList()) do
            if def.name ~= SCOPE then out[#out + 1] = { name = def.name, label = def.label } end
        end
        return out
    end

    local function shareType(value)
        if value == '*' then return '*' end
        return type(value) == 'string' and value ~= SCOPE and mdt.records.type(value) and value or nil
    end

    mdt.callback('management.sharing', { read = true, perm = 'management.view' }, function(a, data)
        local recordType = data.type == nil and '*' or shareType(data.type)
        if not recordType then return nil, 'bad_request' end

        local departments = {}
        for _, dept in ipairs(directory.summary()) do
            departments[#departments + 1] = { id = dept.id, name = dept.name, short = dept.short, colour = dept.colour, type = dept.type }
        end

        local editable = {}
        if a.superadmin then
            for _, dept in ipairs(departments) do editable[#editable + 1] = dept.id end
        else
            editable = mdt.granting(a, 'sharing.manage')
        end

        return { type = recordType, types = shareTypes(), departments = departments, matrix = mdt.sharing.matrix(recordType), editable = editable }
    end)

    -- allow / block are explicit rules (true / false); default removes the rule. Rules only ever grant reads.
    local SHARE <const> = { allow = true, block = false, default = 'default' }

    ---One sharing rule as a statement. `allowed` nil clears it; false is an explicit block.
    local function shareStatement(recordType, owner, viewer, allowed)
        if allowed == nil then
            return { query = 'DELETE FROM blue_mdt_sharing WHERE record_type = ? AND owner_id = ? AND viewer_id = ?', values = { recordType, owner, viewer } }
        end
        return { query = [[INSERT INTO blue_mdt_sharing (record_type, owner_id, viewer_id, allowed) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE allowed = VALUES(allowed)]], values = { recordType, owner, viewer, allowed == true and 1 or 0 } }
    end

    mdt.callback('management.sharing.set', { perm = 'management.view' }, function(a, data)
        local recordType = shareType(data.type)
        local owner, viewer = validate.int(data.owner, 1), validate.int(data.viewer, 1)
        local effect = SHARE[data.effect]
        local mutual = validate.bool(data.mutual)
        if not recordType or not owner or not viewer or owner == viewer or effect == nil then return nil, 'bad_request' end
        if not directory.get(owner) or not directory.get(viewer) then return nil, 'not_found' end

        return locked(function()
            -- A department shares its own records; a mutual rule also shares the other department's records.
            if not may(a, 'sharing.manage', owner) then return nil, 'no_permission' end
            if mutual and not may(a, 'sharing.manage', viewer) then return nil, 'no_permission' end

            local allowed
            if effect ~= 'default' then allowed = effect end

            local before = mdt.sharing.matrix(recordType)
            local statements = { shareStatement(recordType, owner, viewer, allowed) }
            if mutual then statements[2] = shareStatement(recordType, viewer, owner, allowed) end

            -- Both directions commit together, then the rules reload once.
            local ok, failure = commit(a, statements, { 'sharing' })
            if not ok then return nil, failure end

            local function was(o, v) local row = before[tostring(o)]; return row and row[tostring(v)] and row[tostring(v)].explicit end
            local details = { type = recordType, owner = owner, viewer = viewer, effect = data.effect, mutual = mutual, was = was(owner, viewer) }
            mdt.audit.log(a, { action = 'management.sharing', record = { type = 'department', id = owner }, details = details })
            mdt.revisions.save(a, 'department', owner, nil, { summary = 'Sharing changed', changes = { sharing = { details.was, data.effect } } })
            if mutual then
                mdt.audit.log(a, { action = 'management.sharing', record = { type = 'department', id = viewer }, details = { type = recordType, owner = viewer, viewer = owner, effect = data.effect, mutual = true, was = was(viewer, owner) } })
            end

            return committed(a, data, true, { sharing = recordType })
        end)
    end)
end
