-- Department members whether they are online or not: from qbx player_groups (every job a character holds,
-- not only the active one) and individual role grants. For rosters, officer profiles and pickers.
local departments = require 'server.core.departments'
local actor = require 'server.core.actor'
local validate = require 'server.core.validate'

local members = {}
local cache, epoch, versions, versionCount = {}, 0, {}, 0
-- In-flight reads compare the epoch first, so versions can be reclaimed whenever it advances.
-- "Not a member" answers are cached too; cacheCount caps them so lookups of many civilians can't grow it forever.
local cacheCount, CACHE_FALSE_MAX <const> = 0, 5000
local function clear() cache = {}; cacheCount = 0; epoch = epoch + 1; versions = {}; versionCount = 0 end
---Drops one person's cached memberships and profile fields; reads in flight for them come back stale.
---@param cid string
function members.forget(cid)
    if not versions[cid] then
        versionCount = versionCount + 1
        if versionCount > 10000 then return clear() end
    end
    if cache[cid] == false then cacheCount = cacheCount - 1 end
    cache[cid] = nil; versions[cid] = (versions[cid] or 0) + 1
end
actor.onInvalidate(function(src)
    if not src then clear(); return end
    local p = exports.qbx_core:GetPlayer(src)
    if p then members.forget(p.PlayerData.citizenid) end
end)
departments.onChange(clear)

-- Access roles and payroll titles can change independently. Cache only the public
-- job grade names, never wage or bank data, and invalidate on Qbox job changes.
local gradeNames
local function forgetTitles() gradeNames = nil end
departments.onChange(forgetTitles)
AddEventHandler('qbx_core:server:onJobUpdate', forgetTitles)
AddEventHandler('onServerResourceStart', function(resource)
    if resource == 'qbx_core' then forgetTitles() end
end)

function members.gradeTitles()
    if not gradeNames then
        local names = {}
        for job, definition in pairs(exports.qbx_core:GetJobs()) do
            if #departments.forJob(job) > 0 then
                for level, grade in pairs(definition.grades or {}) do
                    if type(grade) == 'table' and type(grade.name) == 'string' then names[job .. ':' .. level] = grade.name end
                end
            end
        end
        gradeNames = names
    end
    return gradeNames
end

function members.jobTitle(membership)
    if not membership.job then return end
    return members.gradeTitles()[membership.job .. ':' .. membership.grade]
end

---@class MdtMemberEntry
---@field citizenid string
---@field name string
---@field callsign string?
---@field photo string?
---@field lastSeen integer?
---@field memberships { department: integer, job: string?, grade: integer?, rank: integer, role: string?, roles: table<integer, true>? }[]

-- Keep the same tie break as the roster query, including duplicate priorities.
local function outranks(role, best)
    return not best or role.rank > best.rank or (role.rank == best.rank and role.id < best.id)
end

-- Resolve each job separately for offline staff and for protection against
-- editing a senior colleague while they happen to be working another job.
local function bestJobRole(dept, cid, job, grade, held)
    local best
    for _, role in ipairs(dept.roles) do
        local automatic, assigned = actor.jobRole(dept, role, cid, job, grade)
        if automatic or assigned then
            if held then held[role.id] = true end
            if outranks(role, best) then best = role end
        end
    end
    return best
end

-- When collecting per-job grades we need only the IDs of existing players.
-- Keep the same membership queries and invalidation checks for both callers.
local function lookup(deptIds, citizenid, includeRoles, jobGrades)
    local jobs, jobList, roleIds = {}, {}, {}
    local filter = type(citizenid) == 'table' and citizenid or citizenid and { citizenid } or nil
    if filter and #filter == 0 then return {} end
    local suffix = filter and ' AND citizenid IN (?)' or ''
    local stamp = epoch
    local stamps = {}; for cid, version in pairs(versions) do stamps[cid] = version end

    for _, deptId in ipairs(deptIds) do
        local dept = departments.get(deptId)

        if dept then
            for job, minGrade in pairs(dept.jobs) do
                if not jobs[job] then jobList[#jobList + 1] = job end
                jobs[job] = jobs[job] or {}
                jobs[job][deptId] = minGrade
            end

            for _, role in ipairs(dept.roles) do roleIds[#roleIds + 1] = role.id end
        end
    end

    ---@type table<string, table<integer, { job: string?, grade: integer?, role: MdtRole?, roles: table<integer, true>? }>>
    local found = {}

    local function slot(cid, deptId)
        found[cid] = found[cid] or {}
        found[cid][deptId] = found[cid][deptId] or { roles = includeRoles == true and {} or nil }
        return found[cid][deptId]
    end

    if #jobList > 0 then
        local rows = MySQL.query.await("SELECT citizenid, `group` AS job, grade FROM player_groups WHERE type = 'job' AND `group` IN (?)" .. suffix, filter and { jobList, filter } or { jobList })

        if not rows or stamp ~= epoch then return {}, 'stale' end
        for _, row in ipairs(rows) do
            for deptId, minGrade in pairs(jobs[row.job] or {}) do
                if row.grade >= minGrade and jobGrades then
                    slot(row.citizenid, deptId)
                    jobGrades[row.citizenid] = jobGrades[row.citizenid] or {}
                    jobGrades[row.citizenid][row.job] = row.grade
                elseif row.grade >= minGrade then
                    local s = slot(row.citizenid, deptId)
                    local dept = departments.get(deptId)
                    local candidate = bestJobRole(dept, row.citizenid, row.job, row.grade, s.roles)
                    if dept.roleBased then
                        -- Training and payroll follow Qbox seniority. A more privileged
                        -- assignment on a second job still protects this member.
                        if not s.job or row.grade > s.grade or (row.grade == s.grade and row.job < s.job) then
                            s.job, s.grade = row.job, row.grade
                        end
                        if candidate and outranks(candidate, s.role) then s.role = candidate end
                    else
                        local rank, current = candidate and candidate.rank or 0, s.role and s.role.rank or 0
                        if not s.job or rank > current or (rank == current and row.job < s.job) then
                            s.job, s.grade, s.role = row.job, row.grade, candidate
                        end
                    end
                end
            end
        end
    end

    if #roleIds > 0 then
        -- Only SQL NULL can create membership without a qualifying job.
        local rows = MySQL.query.await([[SELECT role_id, citizenid, job_scope FROM blue_mdt_role_members
            WHERE role_id IN (?) AND job_scope IS NULL]] .. suffix, filter and { roleIds, filter } or { roleIds })

        if not rows or stamp ~= epoch then return {}, 'stale' end
        for _, row in ipairs(rows) do
            local role = departments.role(row.role_id)
            if role and row.job_scope == nil then
                local s = slot(row.citizenid, role.department)
                if s.roles then s.roles[role.id] = true end
                if outranks(role, s.role) then s.role = role end
            end
        end
    end

    local cids = {}
    for cid in pairs(found) do cids[#cids + 1] = cid end
    if #cids == 0 then
        if stamp ~= epoch then return {}, 'stale' end
        for cid, version in pairs(versions) do if version ~= (stamps[cid] or 0) then return {}, 'stale' end end
        return {}
    end

    local function checked(out)
        if stamp ~= epoch then return {}, 'stale' end
        for cid, version in pairs(versions) do
            if version ~= (stamps[cid] or 0) then
                if not filter then return {}, 'stale' end
                for _, id in ipairs(filter) do if id == cid then return {}, 'stale' end end
            end
        end
        return out
    end

    local people, profiles = {}, {}
    if jobGrades then
        local rows = MySQL.query.await('SELECT citizenid FROM players WHERE citizenid IN (?)', { cids })
        if not rows then return {}, 'stale' end
        for _, row in ipairs(rows) do people[row.citizenid] = true end
        return checked(people)
    end

    for _, row in ipairs(MySQL.query.await('SELECT citizenid, charinfo, UNIX_TIMESTAMP(last_logged_out) AS lastSeen FROM players WHERE citizenid IN (?)', { cids }) or {}) do
        people[row.citizenid] = row
    end

    for _, row in ipairs(MySQL.query.await('SELECT citizenid, callsign, photo FROM blue_mdt_profiles WHERE citizenid IN (?)', { cids }) or {}) do
        profiles[row.citizenid] = row
    end

    local out = {}

    for cid, depts in pairs(found) do
        local person = people[cid]

        if person then
            local info = validate.json(person.charinfo, {})
            local profile = profiles[cid] or {}
            local list = {}

            for deptId, s in pairs(depts) do
                local role = s.role
                list[#list + 1] = { department = deptId, job = s.job, grade = s.grade,
                    rank = role and role.rank or 0, role = role and role.name or nil, roles = s.roles }
            end

            out[cid] = {
                citizenid = cid,
                name = ('%s %s'):format(info.firstname or '', info.lastname or ''):match('^%s*(.-)%s*$'),
                callsign = profile.callsign,
                photo = profile.photo,
                lastSeen = person.lastSeen,
                memberships = list,
            }
        end
    end

    return checked(out)
end

---Every member of these departments (or only `citizenid`, when given).
---@param deptIds integer[]
---@param citizenid string|string[]?
---@param includeRoles boolean? Server-only role IDs for exact audience checks. Never cached or sent to clients.
---@return table<string, MdtMemberEntry>
function members.of(deptIds, citizenid, includeRoles)
    return lookup(deptIds, citizenid, includeRoles)
end

-- Each snapshot combines one active job with all unscoped grants, including
-- denies elsewhere. A grant alone can establish membership if the person has
-- no qualifying job. Never cache these actors.
function members.jobSnapshots(deptId, citizenids)
    local jobs, out = {}, {}
    local found, err = lookup({ deptId }, citizenids, false, jobs)
    if err then return nil, err end
    for cid in pairs(found) do
        local list = {}
        for job, grade in pairs(jobs[cid] or {}) do
            list[#list + 1] = actor.jobSnapshot(cid, job, grade)
        end
        if #list == 0 then list[1] = actor.jobSnapshot(cid) end
        out[cid] = list
    end
    return out
end

---One person's memberships in any department, or nil when they belong to none.
---@param citizenids string[]
---@return table<string, MdtMemberEntry>
function members.batch(citizenids)
    local out, missing, ids = {}, {}, {}
    local stamp = epoch
    local stamps = {}; for cid, version in pairs(versions) do stamps[cid] = version end
    for _, cid in ipairs(citizenids) do
        if cache[cid] ~= nil then if cache[cid] then out[cid] = cache[cid] end else missing[#missing + 1] = cid end
    end
    if #missing > 0 then
        for id in pairs(departments.all()) do ids[#ids + 1] = id end
        local found, err = members.of(ids, missing)
        if err then return {}, err end
        for cid, entry in pairs(found) do out[cid] = entry end
        if stamp ~= epoch then return {}, 'stale' end
    for cid, version in pairs(versions) do
        if version ~= (stamps[cid] or 0) and (function() for _, id in ipairs(citizenids) do if id == cid then return true end end return false end)() then return {}, 'stale' end
    end
        for _, cid in ipairs(missing) do
            if out[cid] then cache[cid] = out[cid]
            elseif cache[cid] == nil then
                if cacheCount >= CACHE_FALSE_MAX then
                    for k, value in pairs(cache) do if value == false then cache[k] = nil end end
                    cacheCount = 0
                end
                cache[cid] = false; cacheCount = cacheCount + 1
            end
        end
    end
    return out
end
function members.get(citizenid)
    local found, err = members.batch({ citizenid })
    return found[citizenid], err
end

-- An employed department takes precedence. Use its strongest role, then its ID.
function members.owner(list)
    local best
    for _, m in ipairs(list) do
        if not best or (m.job and not best.job) or ((not not m.job) == (not not best.job) and ((m.job and m.rank > best.rank) or ((not m.job or m.rank == best.rank) and m.department < best.department))) then best = m end
    end
    return best and best.department
end

-- A character can qualify through several jobs at once. Only list the jobs
-- that still activate each assignment. SQL NULL grants have no job list.
function members.roles(dept, cid)
    if #dept.roles == 0 then return {} end
    local ids, manual, grades = {}, {}, {}
    for _, role in ipairs(dept.roles) do ids[#ids + 1] = role.id end
    for _, row in ipairs(MySQL.query.await([[SELECT role_id, job_scope FROM blue_mdt_role_members
        WHERE role_id IN (?) AND citizenid IN (?) AND job_scope IS NULL]], { ids, { cid } })) do
        if row.job_scope == nil then manual[row.role_id] = true end
    end
    for _, row in ipairs(MySQL.query.await([[SELECT `group` AS job, grade FROM player_groups
        WHERE type = 'job' AND citizenid IN (?)]], { { cid } })) do
        local min = dept.jobs[row.job]
        if min and row.grade >= min then grades[row.job] = row.grade end
    end
    local out = {}
    for _, role in ipairs(dept.roles) do
        local mapped, jobs = false, nil
        for job, grade in pairs(grades) do
            local automatic, assigned = actor.jobRole(dept, role, cid, job, grade)
            if automatic then mapped = true end
            if assigned then
                jobs = jobs or {}
                jobs[#jobs + 1] = job
            end
        end
        if jobs then table.sort(jobs) end
        out[#out + 1] = {
            id = role.id, name = role.name, rank = role.rank,
            manual = manual[role.id] == true or jobs ~= nil, grade = mapped,
            defaultRole = dept.roleBased == true and role.defaultRole == true, jobs = jobs,
        }
    end
    return out
end

return members
