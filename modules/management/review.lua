return function(shared)
    local mdt = shared.mdt
    local model = shared.model
    local directory = shared.directory
    local contains = shared.contains
    local keys = shared.keys
    local chunked = shared.chunked
    local may = shared.may
    local registered = shared.registered
    local locked = shared.locked
    local committed = shared.committed
    local commit = shared.commit

    -- ── Judging a change ─────────────────────────────────────────────────────────────────────────────────

    ---@param a MdtActor
    ---@param deptId integer
    ---@param perms string[]
    ---@return MgmtReviewer
    local function reviewer(a, deptId, perms)
        local m = a.memberships[deptId]
        local held = {}

        return {
            superadmin = a.superadmin,
            citizenid = a.citizenid,
            job = a.job, grade = a.grade, gradeKnown = a.gradeKnown,
            rank = m and m.active and m.rank or -1,
            holds = function(perm)
                if held[perm] == nil then held[perm] = contains(mdt.granting(a, perm), deptId) end
                return held[perm]
            end,
            perms = perms,
        }
    end

    local function roleIds(dept)
        local ids = {}
        for _, role in ipairs(dept.roles) do ids[#ids + 1] = role.id end
        return ids
    end

    local function grantRows(dept)
        local ids = roleIds(dept)
        if #ids == 0 then return {} end
        return chunked('SELECT role_id, citizenid, job_scope FROM blue_mdt_role_members WHERE role_id IN (?) AND job_scope IS NULL', ids)
    end

    local function jobRows(jobs)
        if #jobs == 0 then return {} end
        return chunked("SELECT citizenid, `group` AS job, grade FROM player_groups WHERE type = 'job' AND `group` IN (?)", jobs)
    end

    local function employment(cids)
        return chunked("SELECT citizenid, `group` AS job, grade FROM player_groups WHERE type = 'job' AND citizenid IN (?)", cids)
    end

    ---Collect every job and unrestricted grant for these people. The directory
    ---supplies scoped assignments. An orphaned grant cannot restore access.
    ---@param cids table<string, true>
    ---@param people MgmtPeople
    ---@param grants table[]
    local function gather(cids, people, grants)
        local pending = {}
        for cid in pairs(cids) do
            if not people[cid] then pending[#pending + 1] = cid end
        end
        local list = {}
        for _, row in ipairs(chunked('SELECT citizenid FROM players WHERE citizenid IN (?)', pending)) do
            local cid = row.citizenid
            if cids[cid] and not people[cid] then
                people[cid] = {}
                list[#list + 1] = cid
            end
        end
        if #list == 0 then return end
        for _, row in ipairs(employment(list)) do
            table.insert(people[row.citizenid], { job = row.job, grade = row.grade })
        end
        for _, row in ipairs(chunked('SELECT role_id, citizenid, job_scope FROM blue_mdt_role_members WHERE citizenid IN (?) AND job_scope IS NULL', list)) do
            grants[#grants + 1] = row
        end
    end

    ---The world before and after: every department from the directory, with the target replaced.
    local function worlds(target, before, after, grants)
        local was, now = {}, {}
        for id, dept in pairs(directory.all()) do
            if id ~= target then
                local m = model.snapshot(dept, grants)
                was[id], now[id] = m, m
            end
        end
        was[target], now[target] = before, after
        return was, now
    end

    ---Reviews the change and checks every department it could leave without an administrator.
    ---@return string? error
    ---@return string? detail
    local function judge(a, deptId, before, after)
        local perms = registered()
        local jobs = {}
        for job in pairs(before.jobs) do jobs[job] = true end
        for job in pairs(after.jobs) do jobs[job] = true end

        local rows = jobRows(keys(jobs))
        local cids = model.candidates(before, rows)
        model.candidates(after, rows, cids)

        local people, grants = {}, {}
        gather(cids, people, grants)

        local change = { target = deptId, people = people }
        change.before, change.after = worlds(deptId, before, after, grants)

        local verdict, detail = model.review(change, reviewer(a, deptId, perms))
        if verdict then return verdict, detail end
        if model.lockout(change, deptId, people) then return 'last_admin' end

        -- Some candidate stops administering another department (a deny here reaches their other memberships):
        -- check that department with all of its own candidates.
        for _, otherId in ipairs(model.touched(change)) do
            local other = directory.get(otherId)
            if other then
                local theirs = {}
                for _, row in ipairs(jobRows(keys(other.jobs))) do if other.jobs[row.job] then theirs[row.citizenid] = true end end
                for _, row in ipairs(grantRows(other)) do theirs[row.citizenid] = true end
                gather(theirs, people, grants)

                local wide = { target = deptId, people = people }
                wide.before, wide.after = worlds(deptId, before, after, grants)
                local subset = {}
                for cid in pairs(theirs) do subset[cid] = people[cid] end
                if model.lockout(wide, otherId, subset) then return 'last_admin', other.name end
            end
        end

        return nil
    end

    ---The parts of a department a change is judged on; compared after awaits to catch a reload in between.
    local function shape(dept)
        return dept and model.snapshot(dept, {}) or nil
    end

    ---Re-checks the actor and the department after awaited reads.
    ---@return boolean ok
    ---@return string? error
    local function still(a, perm, deptId, seen)
        if not may(a, perm, deptId, true) then return false, 'no_permission' end
        if not model.same(shape(directory.get(deptId)), seen) then return false, 'stale' end
        return true
    end

    ---@class MgmtPlan
    ---@field statements { query: string, values: any[] }[]
    ---@field action string audit action
    ---@field summary string revision summary
    ---@field details table? audit details
    ---@field result any? reply data
    ---@field duplicate string? error code for a duplicate-key failure
    ---@field recheck fun(): boolean?, string? Optional subject check after reviewing the proposed rights.

    ---Changes a department's roles, grants or jobs. `apply` edits the model copy and returns the SQL plan; the
    ---change is reviewed, checked against the last-administrator rule, committed in one transaction and
    ---published before the reply.
    ---@param a MdtActor
    ---@param data table the request (its `commit` token)
    ---@param deptId integer
    ---@param perm string management permission the change needs in that department
    ---@param apply fun(after: MgmtModel, dept: table): MgmtPlan?, string?
    local function change(a, data, deptId, perm, apply)
        return locked(function()
            if not may(a, perm, deptId) then return nil, 'no_permission' end

            local dept = directory.get(deptId)
            if not dept then return nil, 'not_found' end
            local seen = shape(dept)

            local before = model.snapshot(dept, grantRows(dept))
            local ok, why = still(a, perm, deptId, seen)
            if not ok then return nil, why end

            local after = model.clone(before)
            local plan, err = apply(after, dept)
            if not plan then return nil, err end

            local verdict, detail = judge(a, deptId, before, after)
            if verdict then return nil, verdict, detail end

            if plan.recheck then
                local valid, reason = plan.recheck()
                if not valid then return nil, reason end
            end

            -- Everything above awaited: the actor's own roles, or the department, may have moved meanwhile.
            ok, why = still(a, perm, deptId, seen)
            if not ok then return nil, why end

            if #plan.statements == 0 then return plan.result or true end

            local done, failure = commit(a, plan.statements, { 'departments' }, plan.duplicate or 'name_taken')
            if not done then return nil, failure end

            mdt.audit.log(a, { action = plan.action, record = { type = 'department', id = deptId }, details = plan.details })
            mdt.revisions.save(a, 'department', deptId, nil, { summary = plan.summary, changes = plan.details })

            return committed(a, data, plan.result or true, { department = deptId })
        end)
    end

    ---@return { name: string, label: string, type: string?, grades: { level: integer, name: string }[] }[]
    local function qbxJobs()
        local ok, jobs = pcall(function()
            if GetResourceState('qbx_core') ~= 'started' then return nil end
            return exports.qbx_core:GetJobs()
        end)
        if not ok or type(jobs) ~= 'table' then return {} end

        local out = {}
        for jobName, job in pairs(jobs) do
            local grades = {}
            for level, grade in pairs(job.grades or {}) do
                grades[#grades + 1] = { level = math.tointeger(tonumber(level)) or 0, name = grade.name or tostring(level) }
            end
            table.sort(grades, function(x, y) return x.level < y.level end)
            out[#out + 1] = { name = jobName, label = job.label or jobName, type = job.type, grades = grades }
        end
        table.sort(out, function(x, y) return x.name < y.name end)
        return out
    end

    local function validJob(value)
        return type(value) == 'string' and #value <= 50 and value:match('^[%w_%-]+$') and value or nil
    end

    shared.reviewer = reviewer
    shared.employment = employment
    shared.shape = shape
    shared.change = change
    shared.qbxJobs = qbxJobs
    shared.validJob = validJob
end
