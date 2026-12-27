-- Server observations only. qbx_medical:GetPlayerStatus returns localised prose, so read
-- the same state keys directly to keep the fifteen positions and four severities intact.
local mdt = require 'server.mdt'
local v = mdt.validate
local scene = {}
scene.parts = { 'HEAD', 'NECK', 'SPINE', 'UPPER_BODY', 'LOWER_BODY',
    'LARM', 'LHAND', 'LFINGER', 'LLEG', 'LFOOT', 'RARM', 'RHAND', 'RFINGER', 'RLEG', 'RFOOT' }

local function position(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 and DoesEntityExist(ped) then return GetEntityCoords(ped) end
end

local function location(pos)
    if pos then return ('Grid %.0f, %.0f'):format(pos.x, pos.y) end
end

function scene.distance(src, other)
    if not other or src == other or GetPlayerRoutingBucket(src) ~= GetPlayerRoutingBucket(other) then return end
    local here, there = position(src), position(other)
    if not here or not there then return end
    local d = math.sqrt((here.x - there.x)^2 + (here.y - there.y)^2 + (here.z - there.z)^2)
    if d <= 5.0 then return d end
end

function scene.nearby(src)
    local rows = {}
    for _, raw in ipairs(GetPlayers()) do
        local other = tonumber(raw)
        local dist = scene.distance(src, other)
        if dist then
            local player = exports.qbx_core:GetPlayer(other)
            local p = player and player.PlayerData
            if p and v.citizenid(p.citizenid) then
                local info = p.charinfo or {}
                rows[#rows + 1] = { id = p.citizenid, name = (info.firstname or '') .. ' ' .. (info.lastname or ''),
                    dob = info.birthdate, distance = math.floor(dist * 10 + 0.5) / 10 }
            end
        end
    end
    table.sort(rows, function(l, r) return l.distance < r.distance end)
    return rows
end

function scene.observe(a, cid)
    if a.web then return { injuries = {}, bleed = 0, near = false } end
    local out = { location = location(position(a.source)), injuries = {}, bleed = 0, near = false }
    local other = mdt.sourceOf(cid)
    if not scene.distance(a.source, other) or GetResourceState('qbx_medical') ~= 'started' then return out end
    local state = Player(other).state
    if not state.isLoggedIn then return out end
    for _, part in ipairs(scene.parts) do
        local injury = state['qbx_medical:injuries:' .. part]
        if type(injury) == 'table' then out.injuries[part] = v.int(injury.severity, 1, 4) end
    end
    out.bleed, out.near = v.int(state['qbx_medical:bleedLevel'], 0, 4) or 0, true
    return out
end

-- The MDT's EMS type covers both field and hospital jobs. For custom jobs the
-- dispatch roster, not the job's spelling, determines which calls may be linked.
local function dispatchService(a)
    local ok, units = pcall(function() return exports.blue_dispatch:OnDuty() end)
    if ok and type(units) == 'table' then
        for _, unit in ipairs(units) do
            if unit.src == a.source and unit.citizenid == a.citizenid then return unit.service end
        end
        return nil
    end
    -- Older boards expose GetCall but no roster export. Preserve their stock mapping.
    if a.job == 'ambulance' then return 'ems' end
    if a.job == 'hospital' then return 'hospital' end
end

function scene.call(a, raw)
    local id = v.int(raw, 1, 4294967295)
    if not id or GetResourceState('blue_dispatch') ~= 'started' then return end
    local ok, c = pcall(function() return exports.blue_dispatch:GetCall(id) end)
    if not ok or type(c) ~= 'table' or tonumber(c.id) ~= id then return end
    local service = dispatchService(a)
    local visible = service == 'ems' and (c.service == 'ems' or (c.shared == true and c.service == 'police'))
    if service == 'hospital' then visible = c.service == 'hospital' or type(c.handover) == 'table' end
    if not visible and not a.superadmin then return end
    return { id = id, code = v.text(c.code, 24), title = v.text(c.title, 100),
        at = v.int(c.created, 1), location = tonumber(c.x) and tonumber(c.y) and location(c) or nil }
end

function scene.beds()
    if GetResourceState('blue_dispatch') ~= 'started' then return end
    local ok, list = pcall(function() return exports.blue_dispatch:GetBedBoard() end)
    if ok and type(list) == 'table' then return list end
end

-- Never accept a hospital, patient, time or previous occupant from a screen as proof of a stay.
function scene.stay(cid, raw)
    if type(raw) ~= 'table' or not v.id(raw.hospital) or not v.int(raw.index, 1, 500)
        or not v.int(raw.since, 1, 4102444800) then return end
    for _, h in ipairs(scene.beds() or {}) do
        if h.id == raw.hospital then
            for _, bed in ipairs(h.beds) do
                if bed.index == raw.index and bed.since == raw.since and bed.patient
                    and bed.patient.citizenid == cid and mdt.sourceOf(cid) then
                    return { hospital = h.id, label = h.label, index = bed.index, since = bed.since }
                end
            end
        end
    end
end

return scene
