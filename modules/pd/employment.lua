-- Made with AI. PD Command changes only the officer's current department job.
-- Qbox owns employment. Manual MDT grants are separate and stay under Management.
local mdt = require 'server.mdt'
local policy = require 'modules.pd.policy'
local validate = mdt.validate
local employment = {}
local RANGE <const> = 10
local QUIET <const> = { silent = true, nowatch = true }
local pending = {}

local function player(src)
    local p = exports.qbx_core:GetPlayer(src)
    return p and p.PlayerData
end

-- Mirror qbx_management for each action. A running business service that refuses
-- or fails a check must never fall back to a boss flag.
function employment.allowed(a, dept, action, businessPermission)
    if a.web and (not a.gameSource or action == 'hire') then return false end
    if not dept or dept.type ~= 'police' or not policy.current(a, dept, action) then return false end
    local status = GetResourceState('blue_business')
    if status == 'starting' then return false end
    if status == 'started' then
        local ok, allowed = pcall(function()
            return exports.blue_business:Can(a.gameSource or a.source, a.job, businessPermission or ('staff.' .. action))
        end)
        return ok and allowed == true and policy.current(a, dept, action) == true
    end
    local data = player(a.gameSource or a.source)
    return data ~= nil and data.citizenid == a.citizenid and data.job ~= nil
        and data.job.name == a.job and data.job.isboss == true
end

function employment.rights(a, dept)
    return { hire = employment.allowed(a, dept, 'hire'), grade = employment.allowed(a, dept, 'grade'),
        fire = employment.allowed(a, dept, 'fire') }
end

local function definition(a)
    local job = exports.qbx_core:GetJob(a.job)
    if job and job.grades and job.grades[a.grade] then return job end
end

local function gradeAllowed(a, dept, level, grade)
    if level >= a.grade or level < dept.jobs[a.job] then return false end
    -- A named role no longer identifies a protected Qbox grade. Check the
    -- destination itself before offering it or committing a change.
    if dept.roleBased then return not grade.isboss and not grade.bankAuth end
    local rank = a.memberships[dept.id].rank
    if rank <= 0 then return false end
    for _, role in ipairs(dept.roles) do
        if role.grades[a.job] and role.grades[a.job][level] and (role.rank >= rank or role.admin) then return false end
    end
    return true
end

local function hiring(a, dept, job)
    return GetResourceState('qbx_management') == 'started' and job.grades[0] ~= nil
        and not job.grades[0].isboss and gradeAllowed(a, dept, 0, job.grades[0])
end

local function integer(value, low, high)
    if type(value) == 'number' then return validate.int(value, low, high) end
end

local function reason(value)
    if type(value) ~= 'string' or #value > 2000 or value:find('[%z\1-\8\11\12\14-\31\127]') then return end
    local clean = value:match('^%s*(.-)%s*$')
    local n = utf8.len(clean)
    if n and n >= 3 and n <= 500 then return clean end
end

-- Use the precise job, even in departments mapped to several Qbox jobs. Read
-- persisted grades for offline staff and compare the live copy when available.
local function gradesOf(job, ids)
    local out = {}
    if #ids > 0 then
        for _, row in ipairs(MySQL.query.await([[SELECT citizenid, grade FROM player_groups
            WHERE type = 'job' AND `group` IN (?) AND citizenid IN (?)]], { { job }, ids })) do
            out[row.citizenid] = row.grade
        end
    end
    return out
end

-- A legacy unrestricted assignment applies to every job. Never ask a manager
-- to revoke an assignment held solely for a different job in the department.
local function assignedFor(role, job)
    if not role.manual then return false end
    if not role.jobs then return true end
    for _, name in ipairs(role.jobs) do
        if name == job then return true end
    end
    return false
end

local function senior(a, dept, member, roles, grade)
    local rank = a.memberships[dept.id].rank
    if grade >= a.grade or (not dept.roleBased and member.memberships[1].rank >= rank) then return true end
    for i, role in ipairs(roles) do
        if (role.grade or assignedFor(role, a.job))
            and (dept.roles[i].admin or (not dept.roleBased and role.rank >= rank)) then return true end
    end
    return false
end

function employment.canEdit(a, dept, member, roles)
    if member.citizenid == a.citizenid or not (employment.allowed(a, dept, 'grade') or employment.allowed(a, dept, 'fire')) then
        return false
    end
    local main = member.memberships[1]
    local grade = main.job == a.job and main.grade or gradesOf(a.job, { member.citizenid })[member.citizenid]
    return grade ~= nil and grade >= dept.jobs[a.job] and not senior(a, dept, member, roles, grade)
end

local function employee(a, dept, cid, job)
    if cid == a.citizenid then return nil, 'no_permission' end
    local member, err = policy.subject(a, dept, cid)
    if not member then return nil, err end
    local roles = policy.roles(dept, cid)
    local grade = gradesOf(a.job, { cid })[cid]
    if not grade or grade < dept.jobs[a.job] then return nil, 'not_found' end
    local online = exports.qbx_core:GetPlayerByCitizenId(cid)
    if online and (not online.PlayerData.jobs or online.PlayerData.jobs[a.job] ~= grade) then return nil, 'stale' end
    if senior(a, dept, member, roles, grade) then return nil, 'above_rank' end
    local manual = {}
    for _, role in ipairs(roles) do
        if assignedFor(role, a.job) then
            manual[#manual + 1] = { id = role.id, name = role.name, jobs = role.jobs }
        end
    end
    local current = job.grades[grade]
    return { citizenid = cid, name = member.name, grade = grade,
        gradeName = current and current.name or ('Grade ' .. grade), manualRoles = manual }
end

-- Never accept client-supplied positions or character names.
local function nearby(a, source, cid)
    local data = player(source)
    if not data or data.citizenid ~= cid or data.source ~= source or not data.job or not data.jobs then return nil, 'stale' end
    if cid == a.citizenid or source == a.source then return nil, 'no_permission' end
    if GetPlayerRoutingBucket(a.source) ~= GetPlayerRoutingBucket(source) then return nil, 'too_far' end
    local from, to = GetPlayerPed(a.source), GetPlayerPed(source)
    if not from or from == 0 or not to or to == 0 then return nil, 'too_far' end
    local p, q = GetEntityCoords(from), GetEntityCoords(to)
    if not p or not q or not ((p.x-q.x)^2 + (p.y-q.y)^2 + (p.z-q.z)^2 <= RANGE^2) then return nil, 'too_far' end
    return data
end

-- A candidate without a department job may still hold an unrestricted role.
-- Protect administrators without treating delegation priority as a job grade.
local function protectedCandidate(a, dept, membership)
    if not dept.roleBased then return membership.rank >= a.memberships[dept.id].rank end
    for _, role in ipairs(dept.roles) do
        if role.admin and membership.roles[role.id] then return true end
    end
    return false
end

-- Batch the screening query for everyone in range. A former officer's protected
-- profile can still have an access entry after their last job was removed.
local function eligible(a, dept, ids)
    local result = {}
    if #ids == 0 then return result end
    local members, err = mdt.members.of({ dept.id }, ids, dept.roleBased)
    if err then return nil, err end
    local people, why = mdt.records.envelopes('person', ids)
    if why then return nil, why end
    local protected = {}
    for _, row in ipairs(MySQL.query.await([[SELECT record_id, visibility
        FROM blue_mdt_records WHERE record_type = ? AND record_id IN (?)]], { 'officer', ids })) do
        if row.visibility == 'sealed' or row.visibility == 'restricted' then protected[row.record_id] = true end
    end
    for _, row in ipairs(MySQL.query.await([[SELECT record_id, tag_id
        FROM blue_mdt_record_tags WHERE record_type = ? AND record_id IN (?)]], { 'officer', ids })) do
        local tag = mdt.tags.get(row.tag_id)
        if tag and tag.acl then protected[row.record_id] = true end
    end
    local employed = gradesOf(a.job, ids)
    for _, cid in ipairs(ids) do
        local membership = members[cid] and members[cid].memberships[1]
        if protected[cid] or not people[cid] or not mdt.can(a, 'people.view', people[cid], QUIET) then result[cid] = 'not_found'
        elseif employed[cid] or (membership and membership.job) then result[cid] = 'already_employed'
        elseif membership and protectedCandidate(a, dept, membership) then result[cid] = 'above_rank'
        elseif dept.roleBased then
            -- Stock Qbox may still be waiting for the offline departure sweep.
            -- Do not let a fresh hire re-activate a former job's scoped roles.
            for _, role in ipairs(dept.roles) do
                local jobs = role.jobMembers and role.jobMembers[cid]
                if jobs and jobs[a.job] then result[cid] = 'stale'; break end
            end
        end
    end
    return result
end

local function candidates(a, dept)
    local ids, sources, out = {}, {}, {}
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local data = src and src > 0 and src ~= a.source and player(src)
        local cid = data and validate.citizenid(data.citizenid)
        if cid and data.jobs and data.jobs[a.job] == nil and not sources[cid] and nearby(a, src, cid) then
            ids[#ids + 1], sources[cid] = cid, src
        end
    end
    local excluded, err = eligible(a, dept, ids)
    if not excluded then return nil, err end
    for _, cid in ipairs(ids) do
        local src = sources[cid]
        local data = not excluded[cid] and nearby(a, src, cid)
        if data and data.job.name ~= a.job and data.jobs[a.job] == nil then
            local info = data.charinfo or {}
            local name = validate.text((info.firstname or '') .. ' ' .. (info.lastname or ''), 160) or cid
            out[#out + 1] = { citizenid = cid, source = src, name = name }
        end
    end
    table.sort(out, function(x, y)
        if x.name ~= y.name then return x.name < y.name end
        return x.citizenid < y.citizenid
    end)
    return out
end

local function read(a, data)
    local dept, err = policy.scope(a, data.department, 'pd')
    if not dept then return nil, err end
    local cid = validate.citizenid(data.citizenid)
    if (data.citizenid ~= nil and not cid)
        or (data.candidates ~= nil and (cid or data.candidates ~= true)) then return nil, 'bad_request' end
    local can = employment.rights(a, dept)
    if not (can.hire or can.grade or can.fire) or (data.candidates and not can.hire)
        or (cid and not can.grade and not can.fire) then return nil, 'no_permission' end
    local job = definition(a)
    if not job then return nil, 'employment_failed' end
    local result = { job = { name = a.job, label = job.label }, can = can, grades = {}, hireRange = RANGE,
        roleBased = dept.roleBased == true }
    for level, grade in pairs(job.grades) do
        if gradeAllowed(a, dept, level, grade) then
            local target = { level = level, name = grade.name }
            result.grades[#result.grades + 1] = target
            if level == 0 then result.hireGrade = target end
        end
    end
    table.sort(result.grades, function(x, y) return x.level < y.level end)
    if can.hire and not hiring(a, dept, job) then
        can.hire, result.hireUnavailable = false, 'hire_unavailable'
    elseif can.hire and dept.roleBased and data.candidates then
        -- Converted departments need not have an automatic role. An entry
        -- grade alone never tells the hiring manager what access it grants.
        result.defaultRole = false
        for _, role in ipairs(dept.roles) do
            if role.defaultRole then result.defaultRole = role.name; break end
        end
    end
    if cid then
        result.member, err = employee(a, dept, cid, job)
        if not result.member then return nil, err end
        if not can.fire then
            -- A grade-only manager cannot unlock dismissal by removing roles.
            result.member.manualRoles = nil
        elseif #result.member.manualRoles > 0 then
            can.fire = false
        end
    elseif data.candidates then
        result.candidates = {}
        if can.hire then
            result.candidates, err = candidates(a, dept)
            if not result.candidates then return nil, err end
            if not employment.allowed(a, dept, 'hire') then return nil, 'no_permission' end
        end
    end
    if not policy.current(a, dept) then return nil, 'no_permission' end
    return result
end

-- Wait for consent without holding any personnel or management lock. Late
-- responses cannot resurrect an expired offer.
local function consent(a, dept, source, cid, label)
    if pending[cid] or pending[a.citizenid] then return nil, 'busy' end
    pending[cid], pending[a.citizenid] = true, true
    local result, done = promise.new(), false
    local function finish(answer)
        if not done then done = true; result:resolve(answer) end
    end
    CreateThread(function()
        local target, err = nearby(a, source, cid)
        if not target then return finish(err) end
        if target.job.name == a.job or target.jobs[a.job] ~= nil then return finish('already_employed') end
        if not employment.allowed(a, dept, 'hire') then return finish('no_permission') end
        local ok, answer = pcall(lib.callback.await, 'qbx_management:client:confirmHire', source, a.name, label)
        -- A closed or unavailable alert may return nil. Only an explicit cancel is a refusal.
        if not ok or (answer ~= 'confirm' and answer ~= 'cancel') then return finish('hire_unavailable') end
        finish(answer == 'confirm' and true or 'hire_declined')
    end)
    SetTimeout(45000, function() finish('hire_unavailable') end)
    local answer = Citizen.Await(result)
    pending[cid], pending[a.citizenid] = nil, nil
    if answer == true then return true end
    return nil, answer
end

local function offer(a, dept, source, cid)
    local job = definition(a)
    if not job or not hiring(a, dept, job) then return nil, 'hire_unavailable' end
    local target, err = nearby(a, source, cid)
    if not target then return nil, err end
    local previousJob = target.job.name
    local excluded, why = eligible(a, dept, { cid })
    if not excluded then return nil, why end
    if excluded[cid] then return nil, excluded[cid] end
    if not employment.allowed(a, dept, 'hire') then return nil, 'no_permission' end
    local accepted, failure = consent(a, dept, source, cid, job.label)
    if not accepted then return nil, failure end
    return previousJob
end

-- Stock Qbox rebuilds an active job with its default duty when the grade
-- changes. Only restore duty on the same online character and primary job.
local function restoreDuty(cid, source, job, grade, duty)
    local function current()
        local player = exports.qbx_core:GetPlayer(source)
        local data = player and player.PlayerData
        if data and data.citizenid == cid and data.source == source and data.job and data.job.name == job
            and data.job.grade and data.job.grade.level == grade and data.jobs and data.jobs[job] == grade then
            return data.job
        end
    end
    local active = current()
    if not active then return false end
    if active.onduty == duty then return true end
    exports.qbx_core:SetJobDuty(source, duty)
    active = current()
    return active ~= nil and active.onduty == duty
end

local function apply(a, action, cid, grade)
    if action == 'fire' then return exports.qbx_core:RemovePlayerFromJob(cid, a.job) end
    local source, duty
    if action == 'grade' then
        local player = exports.qbx_core:GetPlayerByCitizenId(cid)
        local data = player and player.PlayerData
        if data and data.citizenid == cid and data.job and data.job.name == a.job and type(data.job.onduty) == 'boolean' then
            source, duty = data.source, data.job.onduty
        end
    end
    -- The optional fourth argument keeps a secondary job secondary on builds
    -- that support it. Stock Qbox also accepts the three required arguments.
    local saved, problem = exports.qbx_core:AddPlayerToJob(cid, a.job, grade, false)
    if saved and source then
        local ok, restored = pcall(restoreDuty, cid, source, a.job, grade, duty)
        -- The membership already changed. Never retry the grade on a duty error.
        if not ok or not restored then return true, nil, true end
    end
    return saved, problem
end

local function notify(a, job, action, cid, after, previousJob)
    local target = exports.qbx_core:GetPlayerByCitizenId(cid)
    local data = target and target.PlayerData
    if not data then return end
    -- A successful membership is durable even if selecting it fails. Check again
    -- before notifying an online recruit, who might now be playing another job.
    if action == 'hire' and previousJob == 'unemployed' and data.job and data.jobs
        and data.job.name == 'unemployed' and data.jobs[a.job] == 0 then
        pcall(function() exports.qbx_core:SetPlayerPrimaryJob(cid, a.job) end)
        target = exports.qbx_core:GetPlayerByCitizenId(cid)
        data = target and target.PlayerData
        if not data then return end
    end
    local message = action == 'fire' and ('Your employment with %s has ended.'):format(job.label)
        or ('Your rank in %s is now %s.'):format(job.label, job.grades[after].name)
    if action == 'hire' and data.job and data.job.name ~= a.job then
        message = message .. ' Select this job before going on duty.'
    end
    exports.qbx_core:Notify(data.source, message, 'inform')
end

local function committed(a, dept, job, action, cid, before, after, note, previousJob)
    local ok, saved, problem, dutyUnconfirmed = pcall(apply, a, action, cid, after)
    mdt.members.forget(cid)
    mdt.records.forget('officer', cid)
    if not ok or not saved then
        if type(problem) == 'table' and problem.code == 'max_jobs' then return nil, 'max_jobs' end
        return nil, 'employment_failed'
    end
    mdt.audit.log(a, { action = 'pd.' .. action, record = { type = 'management_scope', id = dept.id },
        details = { department = dept.id, job = a.job, citizenid = cid, before = before, after = after,
            reason = note, dutyUnconfirmed = dutyUnconfirmed } })
    pcall(notify, a, job, action, cid, after, previousJob)
    if dutyUnconfirmed then return { dutyUnconfirmed = true } end
    return true
end

local function change(a, data, action)
    local dept, err = policy.scope(a, data.department, 'pd', action)
    if not dept then return nil, err end
    if not employment.allowed(a, dept, action) then return nil, 'no_permission' end
    local cid, note = validate.citizenid(data.citizenid), reason(data.reason)
    if not cid or not note then return nil, 'bad_request' end
    if cid == a.citizenid then return nil, 'no_permission' end
    local source, before, after, previousJob
    if action == 'hire' then
        source = integer(data.source, 1, 65535)
        if not source or data.grade ~= nil then return nil, 'bad_request' end
        previousJob, err = offer(a, dept, source, cid)
        if not previousJob then return nil, err end
        before, after = false, 0
    else
        before = integer(data.expectedGrade, 0, 255)
        if not before then return nil, 'bad_request' end
        if action == 'grade' then
            after = integer(data.grade, 0, 255)
            if not after or after == before then return nil, 'bad_request' end
        else
            if data.confirm ~= true then return nil, 'bad_request' end
            after = false
        end
    end

    -- The Management lock protects individual grants and role settings. Recheck
    -- authority and the employment snapshot after waiting for these locks.
    local locks = { { 'management_scope', 'all' }, { 'pd_job', a.job }, { 'pd', dept.id }, { 'officer', cid }, { 'person', cid } }
    local saved, why = mdt.records.lockMany(locks, function()
        if not employment.allowed(a, dept, action) then return nil, 'no_permission' end
        local job = definition(a)
        if not job then return nil, 'employment_failed' end
        if action == 'hire' then
            local excluded, failure = eligible(a, dept, { cid })
            if not excluded then return nil, failure end
            if excluded[cid] then return nil, excluded[cid] end
        else
            local member, failure = employee(a, dept, cid, job)
            if not member then return nil, failure end
            if member.grade ~= before then return nil, 'stale' end
            if action == 'fire' and #member.manualRoles > 0 then return nil, 'manual_roles' end
        end
        if not employment.allowed(a, dept, action) then return nil, 'no_permission' end
        job = definition(a)
        if not job then return nil, 'employment_failed' end
        if action == 'hire' then
            if not hiring(a, dept, job) then return nil, 'hire_unavailable' end
            local current, failure = nearby(a, source, cid)
            if not current then return nil, failure end
            if current.job.name == a.job or current.jobs[a.job] ~= nil then return nil, 'already_employed' end
            if current.job.name ~= previousJob then return nil, 'stale' end
        else
            local live = exports.qbx_core:GetPlayerByCitizenId(cid)
            if live and (not live.PlayerData.jobs or live.PlayerData.jobs[a.job] ~= before) then return nil, 'stale' end
            if action == 'grade' then
                if not job.grades[after] then return nil, 'bad_request' end
                if not gradeAllowed(a, dept, after, job.grades[after]) then return nil, 'above_rank' end
            end
        end
        return committed(a, dept, job, action, cid, before, after, note, previousJob)
    end)
    if not saved then return nil, why end
    -- Invalidate open lists without publishing names, grades or HR notes.
    mdt.broadcast('pd.changed', { department = dept.id }, function(viewer) return policy.current(viewer, dept) end)
    mdt.broadcast('roster.changed', {}, function(viewer) return mdt.can(viewer, 'roster.view', nil, QUIET) end)
    return saved
end

function employment.register()
    local category = { category = 'PD Management' }
    mdt.permission('pd.hire', 'Hire officers', 'Invite a nearby recruit to join your police job at grade 0. Requires hiring authority and their consent.', category)
    mdt.permission('pd.grade', 'Change police ranks', 'Promote or demote officers below your Qbox job grade. Requires employer authority.', category)
    mdt.permission('pd.fire', 'Dismiss officers', 'Remove a lower-grade officer from your current police job after clearing individual MDT roles that apply to it.', category)
    mdt.callback('pd.employment', { read = true, perm = 'pd.view' }, read)
    for _, action in ipairs({ 'hire', 'grade', 'fire' }) do
        mdt.callback('pd.' .. action, { perm = 'pd.' .. action }, function(a, data) return change(a, data, action) end)
    end
end

return employment
