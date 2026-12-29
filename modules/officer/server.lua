-- Officer profile: name, departments and ranks, callsign, photo and unit status. Status changes go through the
-- core callback units.setStatus; this module owns the profile fields and the 'officer' reference type.
local mdt = require 'server.mdt'

local validate = mdt.validate
local departments = mdt.directory
local callsignConfig = mdt.shared.callsign

mdt.permission('officers.view', 'See officer profiles', 'Open the profiles of other department members and find them with @.', {
    category = 'Department', default = { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 },
})
mdt.permission('officers.callsign', 'Set own callsign', 'Change your own callsign.', {
    category = 'Department', default = { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 },
})
mdt.permission('officers.photo', 'Set own photo', 'Take or paste your own profile photo.', {
    category = 'Department', default = { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 },
})
mdt.permission('officers.manage', 'Manage officers', 'Change the callsign and photo of other members of the department.', {
    category = 'Department', default = { police = 3, doj = 2, ems = 3 },
})

mdt.permission('officers.notes', 'Write officer notes', 'Edit the shared notes on officer profiles (training, commendations).', {
    category = 'Department', default = { police = 2, doj = 1, ems = 2 },
})

mdt.permission('officers.access', 'Manage officer access', 'Change officer restrictions and ACLs.', { category = 'Department' })
mdt.permission('officers.seal', 'Seal officers', 'Access sealed officer records.', { category = 'Department' })
mdt.permission('officers.publish', 'Publish officers', 'Make officer records public.', { category = 'Department' })

mdt.upload.purpose('officer.photo', { permission = 'officers.photo' })
-- Uploads prepare a file. The target officer is checked again in mayChange before attachment.
mdt.upload.purpose('officer.managed', { permission = 'officers.manage' })

-- The live notes on each profile. Anyone who may see the officer reads them; officers.notes edits them.
mdt.doc('officer.notes', { label = 'Officer notes', record = 'officer', view = 'officers.view', edit = 'officers.notes' })

local function onDuty(a)
    if not a.onduty or #a.departments == 0 then return false end
    local player = exports.qbx_core:GetPlayer(a.source)
    local data = player and player.PlayerData
    local job = data and data.job
    return job ~= nil and data.citizenid == a.citizenid and job.onduty == true and job.name == a.job
        and job.grade ~= nil and job.grade.level == a.grade
end

-- Profile writes are record-scoped: only the officer's owning department (and seal holders for sealed
-- officers) may change them; ACL departments, named readers and sharing only read. Self-service uses
-- officers.callsign/photo, everyone else officers.manage. Deny wins.
---@param a MdtActor
---@param member MdtMemberEntry
---@param self boolean
---@param field 'callsign'|'photo'
---@param options table?
---@return boolean
local function mayChange(a, member, self, field, options)
    if self and not onDuty(a) then return false end
    if not self and mdt.loaded('roster') then
        local owner = mdt.members.owner(member.memberships)
        if not require('modules.roster.access').rights(a, member, owner).profile then return false end
    end
    return (mdt.can(a, self and 'officers.' .. field or 'officers.manage', { type = 'officer', id = member.citizenid }, options))
end

---@param a MdtActor
---@param data table
---@return MdtMemberEntry? member
---@return boolean self
---@return string? error
local function target(a, data)
    local cid = data.citizenid == nil and a.citizenid or validate.citizenid(data.citizenid)
    if not cid then return nil, false, 'bad_request' end
    if not a.superadmin and #a.departments == 0 then return nil, false, 'no_permission' end

    local member = mdt.members.get(cid)
    if not member then return nil, false, 'not_found' end

    local self = cid == a.citizenid
    if not mdt.can(a, 'officers.view', { type = 'officer', id = cid }) then return nil, false, 'no_permission' end

    return member, self
end

mdt.callback('officer.profile', { read = true, offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    -- Repeat only the caller's own session identity. Never inspect the officer
    -- record here, so neither a seal nor a second department can be inferred.
    if (data.citizenid == nil or data.citizenid == a.citizenid) and not onDuty(a) then
        local own = mdt.units.profile(a.citizenid)
        return {
            citizenid = a.citizenid, name = a.name, callsign = own.callsign, photo = own.photo,
            self = true, identityOnly = true, online = true, status = 'offduty', departments = {},
            can = { callsign = false, photo = false, status = false, training = false },
        }
    end
    local member, self, err = target(a, data)
    if not member then return nil, err end

    local src = mdt.sourceOf(member.citizenid)
    local online = src and mdt.actor(src)
    local list = {}

    for _, m in ipairs(member.memberships) do
        local dept = departments.get(m.department)

        if dept then
            list[#list + 1] = {
                id = dept.id, name = dept.name, short = dept.short, colour = dept.colour, logo = dept.logo,
                role = m.role, rank = m.rank, active = mdt.units.onDuty(online, dept.id),
            }
        end
    end

    table.sort(list, function(x, y) return x.rank > y.rank end)

    local silent = { silent = true }

    return {
        citizenid = member.citizenid,
        name = member.name,
        callsign = member.callsign,
        photo = member.photo,
        online = online ~= nil,
        status = online and mdt.units.statusOf(online) or 'offduty',
        lastSeen = member.lastSeen,
        departments = list,
        self = self,
        can = {
            callsign = mayChange(a, member, self, 'callsign', silent),
            photo = mayChange(a, member, self, 'photo', silent),
            status = self and onDuty(a),
            training = mdt.loaded('roster') and require('modules.roster.access').training(a, member, a.primary),
        },
    }
end)

mdt.callback('officer.update', { offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local member, self, err = target(a, data)
    if not member then return nil, err end

    local fields, changes = {}, {}

    if data.callsign ~= nil then
        if not mayChange(a, member, self, 'callsign') then return nil, 'no_permission' end

        local callsign = validate.text(data.callsign, callsignConfig.maxLength, true)
        if not callsign or (callsign ~= '' and not callsign:match(callsignConfig.pattern)) then return nil, 'bad_callsign' end

        if callsign ~= '' and MySQL.scalar.await('SELECT citizenid FROM blue_mdt_profiles WHERE callsign = ? AND citizenid <> ? LIMIT 1', { callsign, member.citizenid }) then
            return nil, 'callsign_taken'
        end

        fields.callsign = callsign ~= '' and callsign or false
        changes.callsign = { member.callsign, fields.callsign or nil }
    end

    if data.photo ~= nil then
        if not mayChange(a, member, self, 'photo') then return nil, 'no_permission' end
        if type(data.expected) ~= 'table' or type(data.expected.photo) ~= 'string' then return nil, 'bad_request' end

        local photo = data.photo == '' and '' or validate.imageUrl(data.photo)
        if not photo then return nil, 'bad_url' end

        fields.photo = photo ~= '' and photo or false
        changes.photo = { member.photo, fields.photo or nil }
    end

    if not next(fields) then return nil, 'bad_request' end
    -- The callsign query awaited: the record may have been sealed or the actor's grants changed.
    for field in pairs(fields) do
        if not mayChange(a, member, self, field, { silent = true }) then return nil, 'no_permission' end
    end

    -- A second manager may have saved while this edit window was open. Compare under
    -- the profile lock and check the actual department again before changing either field.
    local function recheck(current)
        if data.department ~= nil then
            local id = validate.int(data.department, 1)
            if not id or type(data.expected) ~= 'table' then return nil, 'bad_request' end
            if not mdt.loaded('roster') then return nil, 'no_permission' end
            local people, reason = mdt.members.of({ id }, member.citizenid)
            if reason then return nil, reason end
            if not require('modules.roster.access').rights(a, people[member.citizenid], id).profile then return nil, 'no_permission' end
            if fields.callsign ~= nil and (current.callsign or '') ~= data.expected.callsign then return nil, 'stale' end
        end
        -- Both My profile and Roster must still be editing the image the user saw.
        if fields.photo ~= nil and (current.photo or '') ~= data.expected.photo then return nil, 'stale' end
        if not mdt.current(a) then return nil, 'session_changed' end
        for field in pairs(fields) do
            if not mayChange(a, member, self, field, { silent = true }) then return nil, 'no_permission' end
        end
        return true
    end
    local saved, profile, failure = pcall(mdt.units.saveProfile, member.citizenid, fields, recheck)
    if not saved then
        -- The unique index settles two officers saving the same free callsign at once.
        if tostring(profile):find('Duplicate entry', 1, true) then return nil, 'callsign_taken' end
        error(profile, 0)
    end
    if not profile then return nil, failure end
    mdt.audit.log(a, { action = 'officer.update', record = { type = 'officer', id = member.citizenid }, details = changes })

    return profile
end)

-- '@' finds officers in the editor; chips open their profile.
mdt.record('officer', {
    label = 'Officer',
    permission = 'officers',
    prefix = '@',
    icon = 'badge',
    colour = '#4dabf7',
    route = { page = 'officer', param = 'citizenid' },
    envelopes = function(ids)
        local out = {}
        local batch, err = mdt.members.batch(ids)
        if err then return {}, err end
        for cid, member in pairs(batch) do
            local depts = {}
            for _, m in ipairs(member.memberships) do depts[#depts + 1] = m.department end
            table.sort(depts)
            out[cid] = { department = mdt.members.owner(member.memberships), visibility = 'internal', acl = { departments = depts } }
        end
        return out
    end,
    envelope = function(id)
        local member, err = mdt.members.get(id)
        if not member then return nil, err end
        table.sort(member.memberships, function(a, b) return a.department < b.department end)
        local ids = {}
        for _, m in ipairs(member.memberships) do ids[#ids + 1] = m.department end
        return { visibility = 'internal', department = mdt.members.owner(member.memberships), acl = { departments = ids } }
    end,
    info = function(ids)
        local out = {}
        local rows = MySQL.query.await([[SELECT p.citizenid, p.charinfo, pr.callsign FROM players p
            LEFT JOIN blue_mdt_profiles pr ON pr.citizenid = p.citizenid WHERE p.citizenid IN (?)]], { ids }) or {}

        for _, row in ipairs(rows) do
            local info = validate.json(row.charinfo, {})
            local name = ('%s %s'):format(info.firstname or '', info.lastname or ''):match('^%s*(.-)%s*$')
            out[row.citizenid] = { title = row.callsign and ('%s %s'):format(row.callsign, name) or name, subtitle = 'Officer' }
        end

        return out
    end,
    search = function(_, query, limit)
        local jobs = {}

        for _, dept in pairs(departments.all()) do
            for job in pairs(dept.jobs) do jobs[#jobs + 1] = job end
        end

        if #jobs == 0 then return {} end

        local like = validate.like(query)
        -- Matches by job only (not minimum grade or individual grants): good enough to find someone by name.
        local rows = MySQL.query.await([[SELECT DISTINCT p.citizenid, p.charinfo, pr.callsign FROM player_groups pg
            JOIN players p ON p.citizenid = pg.citizenid
            LEFT JOIN blue_mdt_profiles pr ON pr.citizenid = p.citizenid
            WHERE pg.type = 'job' AND pg.`group` IN (?)
            AND (CONCAT(JSON_VALUE(p.charinfo, '$.firstname'), ' ', JSON_VALUE(p.charinfo, '$.lastname')) LIKE ? OR pr.callsign LIKE ? OR p.citizenid LIKE ?)
            LIMIT ?]], { jobs, like, like, like, limit }) or {}

        local out = {}

        for i, row in ipairs(rows) do
            local info = validate.json(row.charinfo, {})
            local name = ('%s %s'):format(info.firstname or '', info.lastname or ''):match('^%s*(.-)%s*$')
            out[i] = { id = row.citizenid, title = row.callsign and ('%s %s'):format(row.callsign, name) or name, subtitle = row.citizenid }
        end

        return out
    end,
})
