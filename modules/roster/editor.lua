-- The same editor is opened from the full DPS directory and a filtered department.
-- Never use a row's display flags as authority. Re-read the member in the specified department.
local mdt = require 'server.mdt'
local access = require 'modules.roster.access'

mdt.callback('roster.editor', { read = true, perm = 'roster.view' }, function(a, data)
    local id = mdt.validate.int(data.department, 1)
    local cid = mdt.validate.citizenid(data.citizenid)
    if not id or not cid then return nil, 'bad_request' end
    local dept = mdt.directory.get(id)
    if not dept then return nil, 'not_found' end
    local members, why = mdt.members.of({ id }, cid)
    if why then return nil, why end
    local member = members[cid]
    local target = access.membership(member, id)
    if not target then return nil, 'no_permission' end
    local can = access.rights(a, member, id)
    if not can.canEdit or not mdt.can(a, 'officers.view', { type = 'officer', id = cid }) then
        return nil, 'no_permission'
    end

    local roles = can.roles and mdt.members.roles(dept, cid) or {}
    for _, role in ipairs(roles) do
        -- A former employee can still have an unrestricted grant to revoke.
        local assignable = not role.grade and (not dept.roleBased or target.job ~= nil)
        role.editable = (a.superadmin or role.rank < a.memberships[id].rank) and (role.manual or assignable)
    end

    local profile = mdt.units.profile(cid)
    local current, err = mdt.members.of({ id }, cid)
    if err then return nil, err end
    local person = current[cid]
    local latest = access.membership(person, id)
    if not latest or latest.job ~= target.job or latest.grade ~= target.grade
        or latest.role ~= target.role or latest.rank ~= target.rank then return nil, 'stale' end
    local now = access.rights(a, person, id)
    if not now.canEdit or now.roles ~= can.roles or now.profile ~= can.profile then return nil, 'stale' end
    return {
        department = { id = id, name = dept.name, short = dept.short, colour = dept.colour, roleBased = dept.roleBased },
        citizenid = cid, name = person.name, role = latest.role, jobTitle = mdt.members.jobTitle(latest),
        callsign = profile.callsign, photo = profile.photo, roles = roles,
        can = { profile = now.profile, roles = now.roles, training = access.training(a, person, id) },
    }
end)
