return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local directory = shared.directory
    local model = shared.model
    local keys = shared.keys
    local employment = shared.employment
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

        local ids, roles = {}, {}
        for _, role in ipairs(dept.roles) do ids[#ids + 1] = role.id; roles[role.id] = role end
        if #ids == 0 then return validate.pageResult({}, 0, page) end

        local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_role_members WHERE role_id IN (?)', { ids }) or 0
        local rows = MySQL.query.await([[SELECT role_id, citizenid, job_scope, granted_by, UNIX_TIMESTAMP(granted_at) AS at FROM blue_mdt_role_members
        WHERE role_id IN (?) ORDER BY granted_at DESC, role_id, citizenid LIMIT ? OFFSET ?]], { ids, page.perPage, page.offset }) or {}

        local cids = {}
        for _, row in ipairs(rows) do cids[#cids + 1] = row.citizenid; cids[#cids + 1] = row.granted_by end
        local found = names(validate.list(cids, 2 * page.perPage, validate.citizenid))
        if not contains(viewable(a), deptId) then return nil, 'no_permission' end

        local out = {}
        for _, row in ipairs(rows) do
            local role = roles[row.role_id]
            if role then
                -- Show the full stored scope, even after employment ends, so a manager can revoke it.
                local scope = role.jobMembers and role.jobMembers[row.citizenid]
                if row.job_scope ~= nil and not scope then return nil, 'stale' end
                out[#out + 1] = { role = row.role_id, roleName = role.name, citizenid = row.citizenid,
                    jobs = scope and keys(scope) or nil, name = found[row.citizenid] or row.citizenid,
                    grantedBy = row.granted_by and (found[row.granted_by] or row.granted_by) or nil, at = row.at }
            end
        end
        return validate.pageResult(out, total, page)
    end)

    local function qualifyingJobs(dept, cid)
        if not dept.roleBased then return {} end
        return model.qualifyingJobs(dept, employment({ cid }))
    end

    -- Employment can change while the proposed permissions are being reviewed.
    -- Recheck the exact names, so a promotion within the same job is immaterial.
    local function unchangedJobs(dept, cid, jobs)
        if not model.same(jobs, qualifyingJobs(dept, cid)) then return nil, 'stale' end
        return true
    end

    -- Both editors must apply the same server-derived scope to the proposal and SQL.
    -- Repeating an active assignment is idempotent unless an extension was reviewed.
    -- Reissuing a dormant assignment replaces its scope with the jobs currently held.
    local function assignment(a, after, cid, role, enabled, jobs, revokeJob, extend)
        local held = after.grants[cid] or {}
        local previous = held[role.id]
        after.grants[cid] = held

        if not enabled then
            -- A personnel file shows currently qualifying jobs only. Start from
            -- the full stored grant so taking one job off cannot erase another.
            if revokeJob then
                if type(previous) ~= 'table' or not previous[revokeJob] then return nil, 'stale' end
                local kept = model.clone(previous)
                kept[revokeJob] = nil
                if next(kept) then
                    held[role.id] = kept
                    return { query = 'UPDATE blue_mdt_role_members SET job_scope = ? WHERE role_id = ? AND citizenid = ? AND job_scope IS NOT NULL',
                        values = { json.encode(keys(kept)), role.id, cid } }, nil, { revokeJob }
                end
            end
            if not previous then return end
            held[role.id] = nil
            return { query = 'DELETE FROM blue_mdt_role_members WHERE role_id = ? AND citizenid = ?',
                values = { role.id, cid } }, nil, previous ~= true and keys(previous) or nil
        end

        if after.roleBased then
            if not next(jobs) then return nil, 'not_employed' end
            if role.defaultRole then return nil, 'bad_request' end
        end
        if model.granted(previous, jobs) then
            if not extend then return end
            -- Extending a live grant adds qualifying jobs only. Any dormant
            -- scopes still need a separate, explicit removal.
            jobs = model.clone(jobs)
            for job in pairs(previous) do jobs[job] = true end
            if model.same(previous, jobs) then return end
        end

        if not after.roleBased then
            held[role.id] = true
            return { query = 'INSERT IGNORE INTO blue_mdt_role_members (role_id, citizenid, granted_by) VALUES (?, ?, ?)',
                values = { role.id, cid, a.citizenid } }
        end

        local list = keys(jobs)
        held[role.id] = jobs
        if previous then
            return { query = [[UPDATE blue_mdt_role_members SET job_scope = ?, granted_by = ?, granted_at = CURRENT_TIMESTAMP
                WHERE role_id = ? AND citizenid = ? AND job_scope IS NOT NULL]],
                values = { json.encode(list), a.citizenid, role.id, cid } }, nil, list
        end
        return { query = 'INSERT INTO blue_mdt_role_members (role_id, citizenid, granted_by, job_scope) VALUES (?, ?, ?, ?)',
            values = { role.id, cid, a.citizenid, json.encode(list) } }, nil, list
    end

    local function grantChange(a, data, grant)
        local revokeJob = data.revokeJob
        local extend = data.extendJobs ~= nil
        if extend and (not grant or type(data.extendJobs) ~= 'table' or type(data.expectedJobs) ~= 'table'
            or type(data.expectedAdmin) ~= 'boolean') then return nil, 'bad_request' end
        if revokeJob ~= nil and (grant or type(revokeJob) ~= 'string' or revokeJob == '') then return nil, 'bad_request' end
        local roleId = validate.int(data.role, 1)
        local cid = validate.citizenid(data.citizenid)
        local role = roleId and directory.role(roleId)
        if not cid or not roleId then return nil, 'bad_request' end
        if not role then return nil, 'not_found' end

        return change(a, data, role.department, 'roles.assign', function(after, dept)
            local target = after.roles[roleId]
            if not target then return nil, 'not_found' end
            if not a.superadmin and target.rank >= a.memberships[dept.id].rank then return nil, 'above_rank' end
            if grant then
                cid = MySQL.scalar.await('SELECT citizenid FROM players WHERE citizenid = ?', { cid })
                if not cid then return nil, 'unknown_person' end
            end
            local jobs = qualifyingJobs(dept, cid)
            local previous = after.grants[cid] and after.grants[cid][roleId]
            if extend or (not grant and data.expectedJobs ~= nil) then
                if not previous or not model.same(data.expectedJobs, previous ~= true and keys(previous) or false) then return nil, 'stale' end
            end
            if grant and data.expectedAdmin ~= nil and data.expectedAdmin ~= target.admin then return nil, 'stale' end
            if extend and (not model.granted(previous, jobs) or not model.same(data.extendJobs, keys(jobs))) then return nil, 'stale' end
            local statement, err, scope = assignment(a, after, cid, target, grant, jobs, revokeJob, extend)
            if err then return nil, err end
            local function recheck() return unchangedJobs(dept, cid, jobs) end
            local result
            if grant then
                local stored = after.grants[cid][roleId]
                result = { changed = statement ~= nil, jobs = stored ~= true and keys(stored) or false,
                    qualifyingJobs = keys(jobs), admin = target.admin }
            end
            if not statement then
                return { statements = {}, action = 'management.members.unchanged', summary = 'Unchanged',
                    recheck = recheck, result = result }
            end

            return {
                statements = { statement }, duplicate = 'stale',
                recheck = recheck, result = result,
                action = grant and 'management.members.grant' or 'management.members.revoke',
                summary = ('%s %s'):format(target.name, grant and 'given to ' .. cid or 'taken from ' .. cid)
                    .. (revokeJob and ' (' .. revokeJob .. ')' or ''),
                details = { role = roleId, roleName = target.name, citizenid = cid, jobs = scope },
            }
        end)
    end

    mdt.callback('management.members.grant', { perm = 'management.view' }, function(a, data) return grantChange(a, data, true) end)
    mdt.callback('management.members.revoke', { perm = 'management.view' }, function(a, data) return grantChange(a, data, false) end)

    -- The roster submits all changed individual roles as one reviewed transaction.
    -- Revoking a duplicate individual grant leaves automatic membership intact.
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
            local jobs = qualifyingJobs(dept, cid)
            local held = after.grants[cid] or {}
            local seen, statements, edits = {}, {}, {}
            for _, edit in ipairs(changes) do
                if type(edit) ~= 'table' or type(edit.enabled) ~= 'boolean' then return nil, 'bad_request' end
                local roleId = validate.int(edit.id, 1)
                local role = actual[roleId]
                if not role or seen[roleId] then return nil, 'bad_request' end
                seen[roleId] = true
                if not a.superadmin and role.rank >= a.memberships[id].rank then return nil, 'above_rank' end
                local automatic = edit.automatic
                if automatic ~= nil and edit.grade ~= nil and automatic ~= edit.grade then return nil, 'stale' end
                if automatic == nil then automatic = edit.grade end
                if role.name ~= edit.name or role.rank ~= edit.rank or role.grade ~= automatic
                    or role.manual ~= model.granted(held[roleId], jobs) or role.manual == edit.enabled then return nil, 'stale' end
                if role.grade and edit.enabled then return nil, 'bad_request' end
                if edit.revokeJob ~= nil then
                    if edit.enabled or type(edit.revokeJob) ~= 'string' or edit.revokeJob == '' then return nil, 'bad_request' end
                    if not jobs[edit.revokeJob] then return nil, 'stale' end
                end
                if edit.expectedJobs == false and held[roleId] ~= true then return nil, 'stale' end
                local statement, err, scope = assignment(a, after, cid, after.roles[roleId], edit.enabled, jobs, edit.revokeJob)
                if not statement then return nil, err or 'stale' end
                statements[#statements + 1] = statement
                edits[#edits + 1] = { role = roleId, roleName = role.name, enabled = edit.enabled, jobs = scope }
            end
            local function recheck()
                local valid, why = authorised()
                if not valid then return nil, why end
                return unchangedJobs(dept, cid, jobs)
            end
            return {
                statements = statements, recheck = recheck, duplicate = 'stale', action = 'management.members.save',
                summary = ('Updated %d individual roles for %s'):format(#edits, cid),
                details = { citizenid = cid, changes = edits },
            }
        end)
    end)
end
