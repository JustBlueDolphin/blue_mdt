-- Training files are private to one department and service, independent of record sharing.
local mdt = require 'server.mdt'
local policy = {}
local quiet <const> = { silent = true, nowatch = true }
local namespaces <const> = { police = 'pd', doj = 'staff', ems = 'staff', civil = 'staff', lawyer = 'staff' }

local function holds(a, permission)
    if a.superadmin then return true end
    for _, id in ipairs(mdt.granting(a, permission)) do
        if id == a.primary then return true end
    end
    return false
end

-- A primary membership can come from a manual grant and departments may allow off-duty access.
-- Check the live job too, in case its change event has not reached the actor cache yet.
function policy.scope(a, requested, namespace, permission)
    if type(requested) ~= 'number' or not mdt.validate.int(requested, 1) then return nil, 'bad_request' end
    local m = a.memberships[a.primary]
    if requested ~= a.primary or a.onduty ~= true or not m or m.active ~= true or m.viaJob ~= true
        or not namespace or (permission and not holds(a, namespace .. '.' .. permission))
        or not holds(a, namespace .. '.view') or not holds(a, 'roster.view') or not holds(a, 'officers.view') then return nil, 'no_permission' end
    if not mdt.current(a) then return nil, 'session_changed' end
    local dept = mdt.directory.get(a.primary)
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local job = player and player.PlayerData.job
    if not dept or namespaces[dept.type] ~= namespace or not job or job.onduty ~= true or job.name ~= a.job
        or not job.grade or job.grade.level ~= a.grade or not dept.jobs[a.job] or a.grade < dept.jobs[a.job]
        or not mdt.loaded('roster') or not mdt.loaded('officer') then return nil, 'no_permission' end
    return dept
end

-- After a yield, also reject a change between two non-police service types.
function policy.current(a, dept, permission)
    local current = policy.scope(a, dept.id, namespaces[dept.type], permission)
    return current and current.type == dept.type
end

function policy.capabilities(a, dept)
    local manage = mdt.loaded('management') and holds(a, 'management.view')
    local prefix = namespaces[dept.type] .. '.'
    return {
        rank = a.memberships[a.primary].rank,
        manage = holds(a, prefix .. 'manage'), certify = holds(a, prefix .. 'certify'), train = holds(a, prefix .. 'train'),
        roles = manage and holds(a, 'roles.manage'), permissions = manage and holds(a, 'permissions.manage'),
        assign = manage and holds(a, 'roles.assign'),
    }
end

function policy.history(a, dept, cid)
    local prefix = namespaces[dept.type] .. '.'
    return cid == a.citizenid or holds(a, prefix .. 'manage') or holds(a, prefix .. 'train')
end

local function visible(a, envelope)
    if not envelope or (envelope.visibility == 'sealed' and not holds(a, 'officers.seal')) then return false end
    return mdt.can(a, 'officers.view', envelope, quiet)
end

-- Resolve employment afresh from player_groups, including offline officers.
-- A separate grant of MDT access never makes a civilian an employee.
function policy.members(a, dept, ids)
    local found, err = mdt.members.of({ dept.id }, ids)
    if err then return nil, err end
    local employed = {}
    for cid, member in pairs(found) do
        if member.memberships[1].job then employed[#employed + 1] = cid end
    end
    local envelopes, failure = mdt.records.envelopes('officer', employed)
    if failure then return nil, failure end
    local out = {}
    for _, cid in ipairs(employed) do
        if visible(a, envelopes[cid]) then out[cid] = found[cid] end
    end
    return out
end

function policy.subject(a, dept, cid)
    local people, err = policy.members(a, dept, cid)
    if not people then return nil, err end
    if not people[cid] or not mdt.can(a, 'officers.view', { type = 'officer', id = cid }) then return nil, 'not_found' end
    return people[cid]
end

-- Named roles determine who has permission to train. Qbox grades determine
-- whom they can supervise. Keep the original hierarchy for unmigrated desks.
function policy.canSupervise(a, dept, member)
    if member.citizenid == a.citizenid then return false end
    local target = member.memberships[1]
    if dept.roleBased then return target.grade ~= nil and target.grade < a.grade end
    return target.rank < a.memberships[dept.id].rank
end

function policy.summary(member)
    local membership = member.memberships[1]
    return {
        citizenid = member.citizenid, name = member.name, callsign = member.callsign, photo = member.photo,
        role = membership.role, rank = membership.rank, grade = membership.grade,
        jobTitle = mdt.members.jobTitle(membership) or ('Grade ' .. membership.grade),
        active = 0, due = 0, expired = 0, followup = 0,
    }
end

-- Only look up live players for the page being returned. A second job's unit status stays private.
function policy.presence(dept, row)
    local src = mdt.sourceOf(row.citizenid)
    local online = src and mdt.actor(src)
    local onShift = online and online.onduty and online.primary == dept.id and online.memberships[dept.id].viaJob
    row.online = online ~= nil
    row.status = onShift and mdt.units.statusOf(online) or 'offduty'
end

policy.roles = mdt.members.roles

-- Only an invalidation reaches the UI. Keep names, subjects, notes and results in the file.
function policy.changed(a, dept, action, cid, training)
    local prefix = dept.type == 'police' and 'pd.' or 'pd.staff.'
    mdt.audit.log(a, { action = prefix .. action, record = { type = 'officer', id = a.citizenid } })
    mdt.broadcast(prefix .. 'changed', { department = dept.id }, function(viewer)
        if not policy.current(viewer, dept) then return false end
        if not cid then return true end
        if training and not policy.history(viewer, dept, cid) then return false end
        return visible(viewer, mdt.records.envelope('officer', cid))
    end)
end

return policy
