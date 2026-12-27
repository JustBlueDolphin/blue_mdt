return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local directory = shared.directory
    local contains = shared.contains
    local viewable = shared.viewable
    local names = shared.names
    local change = shared.change

    -- ── Individual role grants ───────────────────────────────────────────────────────────────────────────

    mdt.callback('management.members', { read = true, perm = 'management.view' }, function(a, data)
        local deptId = validate.int(data.department, 1)
        if not deptId then return nil, 'bad_request' end
        if not contains(viewable(a), deptId) then return nil, 'no_permission' end
        local page = validate.page(data, 25)

        local dept = directory.get(deptId)
        if not dept then return nil, 'not_found' end

        local ids, roleNames = {}, {}
        for _, role in ipairs(dept.roles) do ids[#ids + 1] = role.id; roleNames[role.id] = role.name end
        if #ids == 0 then return validate.pageResult({}, 0, page) end

        local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_role_members WHERE role_id IN (?)', { ids }) or 0
        local rows = MySQL.query.await([[SELECT role_id, citizenid, granted_by, UNIX_TIMESTAMP(granted_at) AS at FROM blue_mdt_role_members
        WHERE role_id IN (?) ORDER BY granted_at DESC, role_id, citizenid LIMIT ? OFFSET ?]], { ids, page.perPage, page.offset }) or {}

        local cids = {}
        for _, row in ipairs(rows) do cids[#cids + 1] = row.citizenid; cids[#cids + 1] = row.granted_by end
        local found = names(validate.list(cids, 2 * page.perPage, validate.citizenid))
        if not contains(viewable(a), deptId) then return nil, 'no_permission' end

        local out = {}
        for _, row in ipairs(rows) do
            if roleNames[row.role_id] then
                out[#out + 1] = { role = row.role_id, roleName = roleNames[row.role_id], citizenid = row.citizenid, name = found[row.citizenid] or row.citizenid,
                    grantedBy = row.granted_by and (found[row.granted_by] or row.granted_by) or nil, at = row.at }
            end
        end
        return validate.pageResult(out, total, page)
    end)

    local function grantChange(a, data, grant)
        local roleId = validate.int(data.role, 1)
        local cid = validate.citizenid(data.citizenid)
        local role = roleId and directory.role(roleId)
        if not cid or not roleId then return nil, 'bad_request' end
        if not role then return nil, 'not_found' end

        return change(a, data, role.department, 'roles.assign', function(after)
            if grant and not MySQL.scalar.await('SELECT citizenid FROM players WHERE citizenid = ?', { cid }) then return nil, 'unknown_person' end

            local held = after.grants[cid] or {}
            if grant == (held[roleId] == true) then return { statements = {}, action = 'management.members.unchanged', summary = 'Unchanged' } end

            held[roleId] = grant or nil
            after.grants[cid] = held

            local statement = grant
                and { query = 'INSERT IGNORE INTO blue_mdt_role_members (role_id, citizenid, granted_by) VALUES (?, ?, ?)', values = { roleId, cid, a.citizenid } }
                or { query = 'DELETE FROM blue_mdt_role_members WHERE role_id = ? AND citizenid = ?', values = { roleId, cid } }

            return {
                statements = { statement },
                action = grant and 'management.members.grant' or 'management.members.revoke',
                summary = ('%s %s'):format(role.name, grant and 'given to ' .. cid or 'taken from ' .. cid),
                details = { role = roleId, roleName = role.name, citizenid = cid },
            }
        end)
    end

    mdt.callback('management.members.grant', { perm = 'management.view' }, function(a, data) return grantChange(a, data, true) end)
    mdt.callback('management.members.revoke', { perm = 'management.view' }, function(a, data) return grantChange(a, data, false) end)

    -- The roster submits all changed individual roles as one reviewed transaction.
    -- Grade mappings stay intact, including when a duplicate manual grant is taken away.
    mdt.callback('management.members.save', { perm = 'management.view' }, function(a, data)
        if not mdt.loaded('roster') or not mdt.loaded('officer') then return nil, 'no_permission' end
        local id = validate.int(data.department, 1)
        local cid = validate.citizenid(data.citizenid)
        local changes = data.changes
        if not id or not cid or type(changes) ~= 'table' or #changes == 0 then return nil, 'bad_request' end
        local access = require 'modules.roster.access'

        return change(a, data, id, 'roles.assign', function(after, dept)
            if #changes > #dept.roles then return nil, 'bad_request' end
            local function authorised()
                local people, err = mdt.members.of({ id }, cid)
                if err then return nil, err end
                if not people[cid] or not access.rights(a, people[cid], id).roles then return nil, 'no_permission' end
                return true
            end
            local ok, reason = authorised()
            if not ok then return nil, reason end
            local actual = {}
            for _, role in ipairs(mdt.members.roles(dept, cid)) do actual[role.id] = role end
            local held = after.grants[cid] or {}
            local seen, statements, edits = {}, {}, {}
            for _, edit in ipairs(changes) do
                if type(edit) ~= 'table' or type(edit.enabled) ~= 'boolean' then return nil, 'bad_request' end
                local roleId = validate.int(edit.id, 1)
                local role = actual[roleId]
                if not role or seen[roleId] then return nil, 'bad_request' end
                seen[roleId] = true
                if not a.superadmin and role.rank >= a.memberships[id].rank then return nil, 'above_rank' end
                if role.name ~= edit.name or role.rank ~= edit.rank or role.grade ~= edit.grade
                    or role.manual ~= (held[roleId] == true) or role.manual == edit.enabled then return nil, 'stale' end
                if role.grade and edit.enabled then return nil, 'bad_request' end
                held[roleId] = edit.enabled or nil
                statements[#statements + 1] = edit.enabled
                    and { query = 'INSERT IGNORE INTO blue_mdt_role_members (role_id, citizenid, granted_by) VALUES (?, ?, ?)', values = { roleId, cid, a.citizenid } }
                    or { query = 'DELETE FROM blue_mdt_role_members WHERE role_id = ? AND citizenid = ?', values = { roleId, cid } }
                edits[#edits + 1] = { role = roleId, roleName = role.name, enabled = edit.enabled }
            end
            after.grants[cid] = held
            return {
                statements = statements, recheck = authorised, action = 'management.members.save',
                summary = ('Updated %d individual roles for %s'):format(#edits, cid),
                details = { citizenid = cid, changes = edits },
            }
        end)
    end)
end
