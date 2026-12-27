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
---@field own table<string, boolean> explicit grant (true) / deny (false) rows
---@field grades table<string, table<integer, true>> job -> grade -> true

---@class MgmtModel
---@field id integer
---@field jobs table<string, integer> job -> minimum grade
---@field roles table<integer, MgmtRole>
---@field grants table<string, table<integer, true>> citizenid -> individually granted role ids

---@alias MgmtWorld table<integer, MgmtModel> every department, by id
---@alias MgmtPeople table<string, { job: string, grade: integer }[]> citizenid -> every job row they hold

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

---Builds a model from a directory department and individual grants ({ role_id, citizenid } rows, any
---department: rows for other departments' roles are ignored).
---@param dept table mdt.directory.get(id)
---@param grantRows { role_id: integer, citizenid: string }[]
---@return MgmtModel
function model.snapshot(dept, grantRows)
    local m = { id = dept.id, jobs = copy(dept.jobs or {}), roles = {}, grants = {}, everyone = copy(dept.everyone or {}) }

    for _, role in ipairs(dept.roles or {}) do
        m.roles[role.id] = {
            id = role.id, name = role.name, rank = role.rank, colour = role.colour, admin = role.admin == true,
            own = copy(role.own or {}), grades = copy(role.grades or {}),
        }
    end

    for _, row in ipairs(grantRows or {}) do
        if m.roles[row.role_id] then
            m.grants[row.citizenid] = m.grants[row.citizenid] or {}
            m.grants[row.citizenid][row.role_id] = true
        end
    end

    return m
end

---Effective permissions per role: own rows plus everything inherited from lower ranks. Within one rank
---level deny wins, and an inherited deny is never overridden by a higher grant (the foundation's rule).
---@param m MgmtModel
---@return table<integer, table<string, boolean>>
function model.effective(m)
    local list = {}
    for _, role in pairs(m.roles) do list[#list + 1] = role end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.id < b.id
    end)

    local out, below, i = {}, copy(m.everyone or {}), 1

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

---The (job, grade) pairs that carry each role, given the department's job mapping.
---@param m MgmtModel
---@return table<integer, table<string, true>> role id -> 'job:grade' -> true
function model.reach(m)
    local out = {}

    for id, role in pairs(m.roles) do
        local set = {}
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

---The roles one person holds in one department, through any of their job rows or a grant.
---@param m MgmtModel
---@param rows { job: string, grade: integer }[]
---@param cid string
---@return table<integer, true>
---@return boolean member A qualifying job is a membership even without a mapped role.
local function held(m, rows, cid)
    local out, member = {}, false

    for _, row in ipairs(rows) do
        local min = row.job and m.jobs[row.job]
        if min and row.grade and row.grade >= min then
            member = true
            for id, role in pairs(m.roles) do
                local grades = role.grades[row.job]
                if grades and grades[row.grade] then out[id] = true end
            end
        end
    end

    for id in pairs(m.grants[cid] or {}) do
        if m.roles[id] then out[id] = true end
    end

    return out, member or next(out) ~= nil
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

---What one person can do everywhere, as the foundation decides it (actor.granting / actor.denied): an explicit
---deny on any role they hold, in any department, beats every grant and the administrator default.
---@param world MgmtWorld
---@param effs table
---@param cid string
---@param rows { job: string, grade: integer }[]
---@param perms string[] registered permissions
---@return { standing: table<integer, MgmtStanding>, denied: table<string, true>, can: table<integer, table<string, true>> }
function model.person(world, effs, cid, rows, perms)
    local standing, denied = {}, {}

    for deptId, m in pairs(world) do
        local roles, member = held(m, rows or {}, cid)
        if member then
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

    -- A disabled module's grants are still stored, but actor.granting cannot grant them.
    local registered = {}
    for _, perm in ipairs(perms) do registered[perm] = true end
    local can = {}
    for deptId, s in pairs(standing) do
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

    return { standing = standing, denied = denied, can = can }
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

---Citizenids that administer `deptId`, out of `people`.
---@param world MgmtWorld
---@param effs table
---@param deptId integer
---@param people MgmtPeople
---@param perms string[]
---@return table<string, true>
function model.admins(world, effs, deptId, people, perms)
    local out = {}
    for cid, rows in pairs(people) do
        if model.recovers(model.person(world, effs, cid, rows, perms), deptId) then out[cid] = true end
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
---    deleted, remapped, given or taken. A role ranked above the editor loses nothing at all (a deny on a low
---    role is inherited upwards). A role of the editor's own rank loses only what the editor loses too, so a
---    deny inherited by everyone from that rank up is fine but a peer is never singled out.
--- 2. Nobody sets what they do not hold: every matrix cell the change touches (grant, deny or inherit) must be
---    a permission the editor holds here, and every permission that becomes usable for a role (including the
---    administrator default) must be held too.
--- 3. The same holds per person: anything a person can newly use anywhere (a new role, a grade, or a deny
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

    -- Everyone's standing before and after; the editor's own losses bound what peers may lose.
    local states = {}
    for cid, rows in pairs(change.people) do
        states[cid] = {
            was = model.person(change.before, effBeforeAll, cid, rows, who.perms),
            now = model.person(change.after, effAfterAll, cid, rows, who.perms),
        }
    end
    local mine = states[who.citizenid]
    local editorLost = {}
    if mine then
        local now = mine.now.can[target] or {}
        for perm in pairs(mine.was.can[target] or {}) do
            if not now[perm] then editorLost[perm] = true end
        end
    end

    local ids = {}
    for id in pairs(before.roles) do ids[id] = true end
    for id in pairs(after.roles) do ids[id] = true end

    local function grantedTo(m, id)
        local out = {}
        for cid, roles in pairs(m.grants) do if roles[id] then out[cid] = true end end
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
            for _, perm in ipairs(who.perms) do
                if capable(new, effAfter[id], perm) and not capable(old, effBefore[id], perm) and not who.holds(perm) then return 'not_held', perm end
            end
        end
    end

    -- Rule 3: people.
    for cid, state in pairs(states) do
        local was, now = state.was, state.now
        for deptId, set in pairs(now.can) do
            local old = was.can[deptId] or {}
            for perm in pairs(set) do
                if not old[perm] and not who.holds(perm) then return 'not_held', perm end
            end
        end

        if cid ~= who.citizenid then
            local wasRank = was.standing[target] and was.standing[target].rank or -1
            local nowRank = now.standing[target] and now.standing[target].rank or -1
            local rank = math.max(wasRank, nowRank)
            if rank >= who.rank then
                for deptId, set in pairs(was.can) do
                    local new = now.can[deptId] or {}
                    for perm in pairs(set) do
                        if not new[perm] and (rank > who.rank or not editorLost[perm]) then return 'above_rank', cid end
                    end
                end
            end
        end
    end

    return nil
end

---Departments whose administrators this change could affect: the target, and every department in which
---some candidate of the target holds an administrator role (a deny here reaches their other memberships).
---@param change MgmtChange
---@param perms string[]
---@return integer[] others departments other than the target where some candidate stops administering
function model.touched(change, perms)
    local effBefore, effAfter = model.effectiveAll(change.before), model.effectiveAll(change.after)
    local out, seen = {}, {}
    for cid, rows in pairs(change.people) do
        local was = model.person(change.before, effBefore, cid, rows, perms)
        local now = model.person(change.after, effAfter, cid, rows, perms)
        for deptId in pairs(was.standing) do
            if deptId ~= change.target and not seen[deptId] and model.recovers(was, deptId) and not model.recovers(now, deptId) then
                seen[deptId] = true
                out[#out + 1] = deptId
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
---@param perms string[]
---@return boolean
function model.lockout(change, deptId, people, perms)
    local effBefore, effAfter = model.effectiveAll(change.before), model.effectiveAll(change.after)
    return next(model.admins(change.before, effBefore, deptId, people, perms)) ~= nil
        and next(model.admins(change.after, effAfter, deptId, people, perms)) == nil
end

return model
