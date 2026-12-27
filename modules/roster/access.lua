-- Made with AI. Shared by the roster, its editor and the server-side mutation checks.
local mdt = require 'server.mdt'
local access = {}
local quiet <const> = { silent = true, nowatch = true }

local function holds(a, deptId, permission)
    if a.superadmin then return true end
    for _, id in ipairs(mdt.granting(a, permission)) do
        if id == deptId then return true end
    end
    return false
end

-- A manual grant can be primary. A department can also allow off-duty access.
-- Neither counts as working this job. Recheck live data in case an event is pending.
function access.onDuty(a, deptId)
    local m = a and a.memberships[deptId]
    if not m or a.primary ~= deptId or a.onduty ~= true or m.active ~= true or m.viaJob ~= true then return false end
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local data = player and player.PlayerData
    local job = data and data.job
    return job ~= nil and data.citizenid == a.citizenid and job.onduty == true and job.name == a.job
        and job.grade ~= nil and job.grade.level == a.grade
end

function access.directory(a)
    if a.superadmin then return true end
    return holds(a, a.primary, 'roster.directory') and holds(a, a.primary, 'roster.view')
        and holds(a, a.primary, 'officers.view') and access.onDuty(a, a.primary) and mdt.current(a)
end

function access.membership(member, deptId)
    for _, m in ipairs(member and member.memberships or {}) do
        if m.department == deptId then return m end
    end
end

-- A manual role can make someone visible in the directory. Only a job at or
-- above the mapped minimum grade gives them a training file in this department.
function access.training(a, member, deptId)
    local target = access.membership(member, deptId)
    if not target or not target.job or not mdt.loaded('pd') then return false end
    local dept = mdt.directory.get(deptId)
    return dept ~= nil and require('modules.pd.policy').current(a, dept) == true
end

-- Always pass a server-resolved member. Mutations must resolve it afresh and
-- recheck after awaits. Only the caller opening a guarded record audits the view.
function access.rights(a, member, deptId)
    local rights = { canOpen = false, canEdit = false, profile = false, roles = false }
    local target = access.membership(member, deptId)
    if not target or not mdt.loaded('roster') or not mdt.loaded('officer')
        or not mdt.current(a) or not holds(a, deptId, 'roster.view') then return rights end
    local record = mdt.records.envelope('officer', member.citizenid)
    if not record or not mdt.can(a, 'officers.view', record, quiet) then return rights end
    rights.canOpen = true
    if not a.superadmin and (not access.onDuty(a, deptId) or member.citizenid == a.citizenid
        or target.rank >= a.memberships[deptId].rank) then return rights end

    local profile = (a.superadmin or record.department == deptId)
        and holds(a, deptId, 'officers.manage') and mdt.can(a, 'officers.manage', record, quiet)
    local roles = mdt.loaded('management') and holds(a, deptId, 'management.view') and holds(a, deptId, 'roles.assign')
    if not mdt.current(a) or not (a.superadmin or access.onDuty(a, deptId)) then return rights end
    rights.profile, rights.roles, rights.canEdit = profile, roles, profile or roles
    return rights
end

return access
