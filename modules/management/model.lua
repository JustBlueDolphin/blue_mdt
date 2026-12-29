-- Departments as plain data, so a change can be tried on a copy and judged before anything is written.
-- Pure Lua: no natives, no SQL. The server builds models from mdt.directory, applies the requested change to
-- a clone of the target department, and asks review() and lockout() whether it may be saved.
local model = {}

---@class MgmtRole
---@field id integer 0 for a role that is being created
---@field name string
---@field rank integer
---@field colour string?
---@field admin boolean
---@field defaultRole boolean qualifying job holders receive this role
---@field own table<string, boolean> explicit grant (true) / deny (false) rows
---@field grades table<string, table<integer, true>> legacy departments only

---@alias MgmtGrant true|table<string, true> unrestricted manual grant or exact job names

---@class MgmtModel
---@field id integer
---@field roleBased boolean
---@field jobs table<string, integer> job -> minimum grade
---@field roles table<integer, MgmtRole>
---@field grants table<string, table<integer, MgmtGrant>> citizenid -> role id -> scope

---@alias MgmtWorld table<integer, MgmtModel> every department, by id
---@alias MgmtPeople table<string, { job: string, grade: integer }[]> citizenid -> every job row they hold
---@alias MgmtActiveJob { job: string?, grade: integer?, gradeKnown: boolean? }

local function copy(value)
    if type(value) ~= 'table' then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

model.clone = copy

local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= 'table' then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

model.same = same

---The directory already decoded and validated the job scopes used by live actors.
---Only unrestricted manual grants need to be added from the membership query.
---@param dept table mdt.directory.get(id)
---@param grantRows { role_id: integer, citizenid: string, job_scope: string? }[]
---@return MgmtModel
function model.snapshot(dept, grantRows)
    local m = { id = dept.id, roleBased = dept.roleBased == true, jobs = copy(dept.jobs or {}),
        roles = {}, grants = {}, everyone = copy(dept.everyone or {}) }
    for _, role in ipairs(dept.roles or {}) do
        m.roles[role.id] = {
            id = role.id, name = role.name, rank = role.rank, colour = role.colour, admin = role.admin == true,
            defaultRole = m.roleBased and role.defaultRole == true,
            own = copy(role.own or {}), grades = m.roleBased and {} or copy(role.grades or {}),
        }
        if m.roleBased then
            for cid, jobs in pairs(role.jobMembers or {}) do
                m.grants[cid] = m.grants[cid] or {}
                m.grants[cid][role.id] = copy(jobs)
            end
        end
    end

    for _, row in ipairs(grantRows or {}) do
        if m.roles[row.role_id] and row.job_scope == nil then
            local assigned = m.grants[row.citizenid] or {}
            assigned[row.role_id] = assigned[row.role_id] or true
            m.grants[row.citizenid] = assigned
        end
    end

    return m
end

---Independent roles start with Everyone. Only legacy departments inherit lower ranks.
---@param m MgmtModel
---@return table<integer, table<string, boolean>>
function model.effective(m)
    local out = {}
    if m.roleBased then
        for id, role in pairs(m.roles) do
            local effective = copy(m.everyone or {})
            for perm, effect in pairs(role.own) do effective[perm] = effect end
            out[id] = effective
        end
        return out
    end

    local list = {}
    for _, role in pairs(m.roles) do list[#list + 1] = role end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.id < b.id
    end)

    local below, i = copy(m.everyone or {}), 1

    while i <= #list do
        local rank, level, j = list[i].rank, {}, i

        while j <= #list and list[j].rank == rank do
            local role = list[j]
            local effective = copy(below)

            for perm, effect in pairs(role.own) do
                if effective[perm] ~= false then effective[perm] = effect end
            end

            out[role.id] = effective

            for perm, effect in pairs(role.own) do
                if level[perm] == nil or effect == false then level[perm] = effect end
            end

            j = j + 1
        end

        local nextBelow = copy(below)
        for perm, effect in pairs(level) do
            if nextBelow[perm] ~= false then nextBelow[perm] = effect end
        end
        below = nextBelow
        i = j
    end

    return out
end

---The eligibility rules for each protected role, including the minimum grade of
---any job which can activate a scoped grant. Editing job links must respect priority.
---@param m MgmtModel
---@return table<integer, table<string, integer|true>>
function model.reach(m)
    local out = {}

    for id, role in pairs(m.roles) do
        local set = role.defaultRole and copy(m.jobs) or {}
        for job, grades in pairs(role.grades) do
            local min = m.jobs[job]
            if min then
                for grade in pairs(grades) do
                    if grade >= min then set[job .. ':' .. grade] = true end
                end
            end
        end
        out[id] = set
    end
    for _, grants in pairs(m.grants) do
        for id, scope in pairs(grants) do
            if out[id] and scope ~= true then
                for job in pairs(scope) do out[id][job] = m.jobs[job] end
            end
        end
    end

    return out
end

---Everyone who holds, or could hold, a role of the department: job rows of its jobs and its grants.
---@param m MgmtModel
---@param jobRows { citizenid: string, job: string }[]
---@param into table<string, true>?
---@return table<string, true>
function model.candidates(m, jobRows, into)
    local out = into or {}
    for _, row in ipairs(jobRows or {}) do
        if m.jobs[row.job] then out[row.citizenid] = true end
    end
    for cid, roles in pairs(m.grants) do
        if next(roles) then out[cid] = true end
    end
    return out
end

local function qualifies(m, row)
    local min = row and row.job and m.jobs[row.job]
    return min ~= nil and (not m.roleBased or row.gradeKnown ~= false)
        and type(row.grade) == 'number' and row.grade >= min and row.grade % 1 == 0
end

---The member editor sees each qualifying job. An actor has exactly one active job.
---@param m MgmtModel
---@param rows { job: string, grade: integer }[]
---@return table<string, true>
function model.qualifyingJobs(m, rows)
    local jobs = {}
    for _, row in ipairs(rows) do
        if qualifies(m, row) then jobs[row.job] = true end
    end
    return jobs
end

---@param scope MgmtGrant?
---@param jobs table<string, true>
---@return boolean
function model.granted(scope, jobs)
    if not scope then return false end
    if scope == true then return true end
    for job in pairs(scope) do if jobs[job] then return true end end
    return false
end

---The roles one person holds in one department while working a specific job.
---@param m MgmtModel
---@param active MgmtActiveJob
---@param cid string
---@return table<integer, true>? nil for no membership, empty set for a qualifying job without roles
local function held(m, active, cid)
    local viaJob = qualifies(m, active)
    local assigned = m.grants[cid]
    if not viaJob and not assigned then return end

    local out = {}
    if viaJob then
        for id, role in pairs(m.roles) do
            if m.roleBased then
                if role.defaultRole then out[id] = true end
            else
                local grades = role.grades[active.job]
                if grades and grades[active.grade] then out[id] = true end
            end
        end
    end

    for id, scope in pairs(assigned or {}) do
        if m.roles[id] and (scope == true or (viaJob and scope[active.job])) then out[id] = true end
    end

    if viaJob or next(out) then return out end
end

---Effective permissions of every role of every department.
---@param world MgmtWorld
---@return table<integer, table<integer, table<string, boolean>>> department -> role -> perm -> effect
function model.effectiveAll(world)
    local out = {}
    for id, m in pairs(world) do out[id] = model.effective(m) end
    return out
end

---@class MgmtStanding
---@field roles table<integer, true>
---@field rank integer
---@field admin boolean

---A denial on any role held while working this job, including an unrestricted
---assignment in another department, beats every grant and the administrator default.
---@param world MgmtWorld
---@param effs table
---@param cid string
---@param active MgmtActiveJob
---@return { standing: table<integer, MgmtStanding>, denied: table<string, true> }
local function memberships(world, effs, cid, active)
    local standing, denied = {}, {}

    for deptId, m in pairs(world) do
        local roles = held(m, active, cid)
        if roles then
            local s = { roles = roles, rank = 0, admin = false }
            for id in pairs(roles) do
                local role = m.roles[id]
                if role.rank > s.rank then s.rank = role.rank end
                if role.admin then s.admin = true end
                for perm, effect in pairs(effs[deptId][id]) do
                    if effect == false then denied[perm] = true end
                end
            end
            standing[deptId] = s
        end
    end
    return { standing = standing, denied = denied }
end

---Evaluate all permissions only for delegation review. Recovery needs just the
---held administrator roles and the two denials that can prevent recovery.
---@param world MgmtWorld
---@param effs table
---@param cid string
---@param active MgmtActiveJob
---@param perms string[] registered permissions
---@return { standing: table<integer, MgmtStanding>, denied: table<string, true>, can: table<integer, table<string, true>> }
function model.person(world, effs, cid, active, perms)
    local person = memberships(world, effs, cid, active)
    local denied = person.denied
    -- A disabled module's grants are still stored, but actor.granting cannot grant them.
    local registered = {}
    for _, perm in ipairs(perms) do registered[perm] = true end
    local can = {}
    for deptId, s in pairs(person.standing) do
        local set = {}
        if s.admin then
            for _, perm in ipairs(perms) do if not denied[perm] then set[perm] = true end end
        end
        for perm, granted in pairs(world[deptId].everyone or {}) do
            if granted and registered[perm] and not denied[perm] then set[perm] = true end
        end
        for id in pairs(s.roles) do
            for perm, effect in pairs(effs[deptId][id]) do
                if effect == true and registered[perm] and not denied[perm] then set[perm] = true end
            end
        end
        can[deptId] = set
    end

    person.can = can
    return person
end

-- What a department administrator needs to be able to fix anything: open the page and edit the matrix.
model.RECOVERY = { 'management.view', 'permissions.manage' }

---Whether this person can administer the department: an admin role there, and no deny anywhere on what
---recovery needs (a deny beats the admin default, so such a person could not undo a mistake).
---@param p table model.person()
---@param deptId integer
---@return boolean
function model.recovers(p, deptId)
    local s = p.standing[deptId]
    if not s or not s.admin then return false end
    for _, perm in ipairs(model.RECOVERY) do
        if p.denied[perm] then return false end
    end
    return true
end

-- A denial or a grant in a second job cannot mask a change in the first. A
-- person without any jobs still has a context for unrestricted manual grants.
local NO_JOB <const> = { {} }
local function contexts(rows) return #rows > 0 and rows or NO_JOB end

---Citizenids that administer `deptId`, out of `people`.
---@param world MgmtWorld
---@param effs table
---@param deptId integer
---@param people MgmtPeople
---@return table<string, true>
function model.admins(world, effs, deptId, people)
    local out = {}
    for cid, rows in pairs(people) do
        for _, active in ipairs(contexts(rows)) do
            if model.recovers(memberships(world, effs, cid, active), deptId) then
                out[cid] = true
                break
            end
        end
    end
    return out
end

---Permissions a role can use: explicit/inherited grants, and the administrator default where not denied.
local function capable(role, effective, perm)
    local effect = effective and effective[perm]
    return effect == true or (role and role.admin and effect ~= false) or false
end

---@class MgmtReviewer
---@field superadmin boolean
---@field citizenid string
---@field job string
---@field grade integer
---@field gradeKnown boolean?
---@field rank integer the actor's highest rank in this department (-1 when not a member)
---@field holds fun(perm: string): boolean the actor holds the permission in this department now
---@field perms string[] every registered permission

---@class MgmtChange
---@field target integer the department being changed
---@field before MgmtWorld
---@field after MgmtWorld only `target` differs from `before`
---@field people MgmtPeople every candidate of the target department, with all their job rows

---Judges a change made by a non-super-admin. Rules:
--- 1. Roles ranked at or above the editor's highest role here are protected: they cannot be created, edited,
---    deleted, remapped, given or taken. The same protections apply to legacy inherited permissions.
--- 2. Nobody sets what they do not hold: every matrix cell the change touches (grant, deny or inherit) must be
---    a permission the editor holds here, and every permission that becomes usable for a role (including the
---    administrator default) must be held too.
--- 3. The same holds per job: anything a person can newly use anywhere (a new role, a job, or a deny
---    that stops applying) must be held by the editor here. People ranked above the editor lose nothing;
---    people of the editor's rank lose only what the editor loses too.
---@param change MgmtChange
---@param who MgmtReviewer
---@return string? error 'above_rank' | 'not_held'
---@return string? detail the permission, role or person concerned
function model.review(change, who)
    if who.superadmin then return nil end

    local target = change.target
    local before, after = change.before[target], change.after[target]
    local effBeforeAll, effAfterAll = model.effectiveAll(change.before), model.effectiveAll(change.after)
    local effBefore, effAfter = effBeforeAll[target], effAfterAll[target]
    local reachBefore, reachAfter = model.reach(before), model.reach(after)

    -- Only losses in the editor's active job can justify an equivalent loss for a peer.
    local active = { job = who.job, grade = who.grade, gradeKnown = who.gradeKnown }
    local wasMine = model.person(change.before, effBeforeAll, who.citizenid, active, who.perms)
    local nowMine = model.person(change.after, effAfterAll, who.citizenid, active, who.perms)
    local editorLost = {}
    local retained = nowMine.can[target] or {}
    for perm in pairs(wasMine.can[target] or {}) do
        if not retained[perm] then editorLost[perm] = true end
    end

    local ids = {}
    for id in pairs(before.roles) do ids[id] = true end
    for id in pairs(after.roles) do ids[id] = true end

    local function grantedTo(m, id)
        local out = {}
        for cid, roles in pairs(m.grants) do out[cid] = roles[id] end
        return out
    end

    -- Rule 1: protected roles.
    for id in pairs(ids) do
        local old, new = before.roles[id], after.roles[id]
        if (old and old.rank >= who.rank) or (new and new.rank >= who.rank) then
            local label = (new or old).name
            if not old or not new or not same(old, new) then return 'above_rank', label end
            if not same(reachBefore[id], reachAfter[id]) then return 'above_rank', label end
            if not same(grantedTo(before, id), grantedTo(after, id)) then return 'above_rank', label end
            for _, perm in ipairs(who.perms) do
                if capable(old, effBefore[id], perm) and not capable(new, effAfter[id], perm)
                    and (old.rank > who.rank or not editorLost[perm]) then return 'above_rank', label end
            end
        end
    end

    -- Rule 2: matrix cells and role capabilities.
    for id in pairs(ids) do
        local old, new = before.roles[id], after.roles[id]
        -- Check only live permissions, just like the matrix and the capability check below.
        for _, perm in ipairs(who.perms) do
            if (old and old.own[perm]) ~= (new and new.own[perm]) and not who.holds(perm) then return 'not_held', perm end
        end
        if new then
            local promoting = new.admin and not (old and old.admin)
            for _, perm in ipairs(who.perms) do
                if capable(new, effAfter[id], perm) and (promoting or not capable(old, effBefore[id], perm))
                    and not who.holds(perm) then return 'not_held', perm end
            end
        end
    end

    -- Rule 3: evaluate rights one job at a time. As in the roster editor, the
    -- person's highest priority in this department protects them across jobs.
    for cid, rows in pairs(change.people) do
        local rank, lost = -1, {}
        for _, context in ipairs(contexts(rows)) do
            local was = model.person(change.before, effBeforeAll, cid, context, who.perms)
            local now = model.person(change.after, effAfterAll, cid, context, who.perms)
            for deptId, set in pairs(now.can) do
                local old = was.can[deptId] or {}
                for perm in pairs(set) do
                    if not old[perm] and not who.holds(perm) then return 'not_held', perm end
                end
            end

            if cid ~= who.citizenid then
                if was.standing[target] then rank = math.max(rank, was.standing[target].rank) end
                if now.standing[target] then rank = math.max(rank, now.standing[target].rank) end
                for deptId, set in pairs(was.can) do
                    local new = now.can[deptId] or {}
                    for perm in pairs(set) do
                        if not new[perm] then lost[perm] = true end
                    end
                end
            end
        end
        if rank >= who.rank then
            for perm in pairs(lost) do
                if rank > who.rank or not editorLost[perm] then return 'above_rank', cid end
            end
        end
    end

    return nil
end

---Departments whose administrators this change could affect: the target, and every department in which
---some candidate of the target holds an administrator role (a deny here reaches their other memberships).
---@param change MgmtChange
---@return integer[] others departments other than the target where some candidate stops administering
function model.touched(change)
    local effBefore, effAfter = model.effectiveAll(change.before), model.effectiveAll(change.after)
    local out, seen = {}, {}
    for cid, rows in pairs(change.people) do
        for _, active in ipairs(contexts(rows)) do
            local was = memberships(change.before, effBefore, cid, active)
            local now = memberships(change.after, effAfter, cid, active)
            for deptId in pairs(was.standing) do
                if deptId ~= change.target and not seen[deptId] and model.recovers(was, deptId) and not model.recovers(now, deptId) then
                    seen[deptId] = true
                    out[#out + 1] = deptId
                end
            end
        end
    end
    table.sort(out)
    return out
end

---True when the change takes `deptId` from one or more administrators to none. `people` must hold every
---candidate of that department.
---@param change MgmtChange
---@param deptId integer
---@param people MgmtPeople
---@return boolean
function model.lockout(change, deptId, people)
    local effBefore, effAfter = model.effectiveAll(change.before), model.effectiveAll(change.after)
    return next(model.admins(change.before, effBefore, deptId, people)) ~= nil
        and next(model.admins(change.after, effAfter, deptId, people)) == nil
end

return model
