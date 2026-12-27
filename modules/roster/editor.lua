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
    if not member then return nil, 'no_permission' end
    local can = access.rights(a, member, id)
    if not can.canEdit or not mdt.can(a, 'officers.view', { type = 'officer', id = cid }) then
        return nil, 'no_permission'
    end

    local roles = can.roles and mdt.members.roles(dept, cid) or {}
    for _, role in ipairs(roles) do
        role.editable = (a.superadmin or role.rank < a.memberships[id].rank) and (not role.grade or role.manual)
    end

    local profile = mdt.units.profile(cid)
    local current, err = mdt.members.of({ id }, cid)
    if err then return nil, err end
    local person = current[cid]
    if not person then return nil, 'stale' end
    local now = access.rights(a, person, id)
    if not now.canEdit or now.roles ~= can.roles or now.profile ~= can.profile then return nil, 'stale' end
    return {
        department = { id = id, name = dept.name, short = dept.short, colour = dept.colour },
        citizenid = cid, name = person.name, role = person.memberships[1].role,
        callsign = profile.callsign, photo = profile.photo, roles = roles,
        can = { profile = now.profile, roles = now.roles, training = access.training(a, person, id) },
    }
end)
