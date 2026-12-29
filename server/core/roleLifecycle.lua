-- Made with AI. A job-scoped assignment ends with that employment, including
-- when Qbox removes an offline character from another resource. A grade change
-- or switching primary jobs is not a departure. Legacy individual grants stay.
local departments = require 'server.core.departments'
local members = require 'server.core.members'
local records = require 'server.core.records'
local lifecycle = {}

local function eachScope(fn)
    for id, dept in pairs(departments.all()) do
        for _, role in ipairs(dept.roles) do
            for cid, jobs in pairs(role.jobMembers or {}) do
                fn(id, role.id, cid, jobs)
            end
        end
    end
end

-- The directory lock prevents a concurrent manager's change from being overwritten.
-- Preserve other jobs on a multi-job grant, and never turn an empty scope into NULL.
local function remove(departures)
    local changes = {}
    eachScope(function(id, role, cid, jobs)
        local left = departures[cid]
        if not left then return end
        local kept, removed = {}, {}
        for job in pairs(jobs) do
            if left[job] then removed[#removed + 1] = job else kept[#kept + 1] = job end
        end
        if #removed == 0 then return end
        table.sort(kept)
        table.sort(removed)
        if #kept == 0 then
            changes[#changes + 1] = {
                query = 'DELETE FROM blue_mdt_role_members WHERE role_id = ? AND citizenid = ? AND job_scope IS NOT NULL',
                values = { role, cid },
            }
        else
            changes[#changes + 1] = {
                query = 'UPDATE blue_mdt_role_members SET job_scope = ? WHERE role_id = ? AND citizenid = ? AND job_scope IS NOT NULL',
                values = { json.encode(kept), role, cid },
            }
        end
        changes[#changes + 1] = {
            query = [[INSERT INTO blue_mdt_audit (department_id, action, record_type, record_id, details)
                VALUES (?, 'management.members.departure', 'department', ?, ?)]],
            values = { id, tostring(id), json.encode({ role = role, citizenid = cid, jobs = removed }) },
        }
    end)
    if #changes == 0 then return false end
    assert(MySQL.transaction.await(changes), 'could not expire departed staff assignments')
    return true
end

-- Read only employees with a scoped assignment, in bounded batches. A change in
-- grade or current active job never ends an employment relationship.
local function missingJobs()
    local people, assigned = {}, {}
    eachScope(function(_, _, cid, jobs)
        if not assigned[cid] then
            assigned[cid] = {}
            people[#people + 1] = cid
        end
        for job in pairs(jobs) do assigned[cid][job] = true end
    end)
    for start = 1, #people, 200 do
        local batch = {}
        for n = start, math.min(start + 199, #people) do batch[#batch + 1] = people[n] end
        local rows = assert(MySQL.query.await(
            "SELECT citizenid, `group` AS job FROM player_groups WHERE type = 'job' AND citizenid IN (?)",
            { batch }), 'could not verify role employment')
        for _, row in ipairs(rows) do
            if assigned[row.citizenid] then assigned[row.citizenid][row.job] = nil end
        end
    end
    for _, cid in ipairs(people) do
        if not next(assigned[cid]) then assigned[cid] = nil end
    end
    return assigned
end

-- Run once under the startup policy lock.
function lifecycle.reconcile()
    local departed = missingJobs()
    if next(departed) and remove(departed) then departments.reload() end
end

-- Batch the source and character events emitted for the same removal. Take
-- the same locks in the same order as management and do not block Qbox's event.
local pending, scheduled, retry = {}, false, false
local function schedule(delay)
    if scheduled then return end
    scheduled = true
    SetTimeout(delay, function()
        local batch = pending
        pending = {}
        local ok, reason = pcall(records.lock, 'management_scope', 'all', function()
            if not retry and not departments.settled() then error('policy reload pending') end
            departments.change(function()
                -- A failed transaction or reload must not let a rehire retain stale powers.
                retry = true
                departments.committed()
                if remove(batch) or delay > 0 then departments.reload() end
                departments.published()
                retry = false
            end)
        end)
        scheduled = false
        if not ok then
            for cid, jobs in pairs(batch) do
                pending[cid] = pending[cid] or {}
                for job in pairs(jobs) do pending[cid][job] = true end
            end
            lib.print.error(('Retrying role expiry after employment change: %s'):format(reason))
        end
        if next(pending) then schedule(ok and 0 or 5000) end
    end)
end

local function changed(cid, job, grade)
    if type(cid) ~= 'string' or type(job) ~= 'string' then return end
    members.forget(cid)
    if grade ~= nil or #departments.forJob(job) == 0 then return end
    pending[cid] = pending[cid] or {}
    pending[cid][job] = true
    schedule(0)
end

-- Stock Qbox can remove an offline job without emitting either group event.
-- Check only scoped employees. A long-running query never holds the policy
-- lock and cannot expire an assignment added during the read.
local function scan()
    if scheduled or not departments.settled() then return end
    local snapshot = departments.all()
    local absent = missingJobs()
    if not next(absent) or snapshot ~= departments.all() then return end
    for cid, jobs in pairs(absent) do
        for name in pairs(jobs) do changed(cid, name) end
    end
end

function lifecycle.watch()
    CreateThread(function()
        while true do
            Wait(5000)
            local ok, reason = pcall(scan)
            if not ok then lib.print.error(('Unable to check scoped employment: %s'):format(reason)) end
        end
    end)
end

function lifecycle.listen()
    AddEventHandler('qbx_core:server:onGroupChange', function(cid, name, kind, grade)
        if kind == 'job' then changed(cid, name, grade) end
    end)
    -- Some Qbox builds send only the source-based event for online removals.
    AddEventHandler('qbx_core:server:onGroupUpdate', function(src, name, grade)
        if not name or grade ~= nil then return end
        local player = exports.qbx_core:GetPlayer(src)
        local data = player and player.PlayerData
        if data and data.jobs and data.jobs[name] == nil then changed(data.citizenid, name) end
    end)
end

return lifecycle
