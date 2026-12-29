-- Units: everyone on duty in an MDT department, with callsign and status. Status lives in memory and in the
-- player's state bags `mdtStatus` and `mdtCallsign` (replicated, so other resources can read them).
-- Changes are pushed to open MDTs as 'units.changed', at most twice a second.
local sharedConfig = require 'config.shared'
local actor = require 'server.core.actor'
local api = require 'server.core.api'
local departments = require 'server.core.departments'

local units = {}

local STATUSES = {}
for _, s in ipairs(sharedConfig.statuses) do STATUSES[s.value] = true end
units.STATUSES = STATUSES

---@type table<string, { status: string, at: integer }>
local status = {}
---@type table<string, { callsign: string?, photo: string? }>
local profiles = {}

local function detached(p) return { callsign = p.callsign, photo = p.photo } end

---@param citizenid string
---@return { callsign: string?, photo: string? } a copy; only saveProfile changes the cache
function units.profile(citizenid)
    local cached = profiles[citizenid]
    if cached then return detached(cached) end

    local row = MySQL.single.await('SELECT callsign, photo FROM blue_mdt_profiles WHERE citizenid = ?', { citizenid })
    local loaded = { callsign = row and row.callsign or nil, photo = row and row.photo or nil }
    -- A save that committed while this row was read has already published the newer profile.
    if not profiles[citizenid] then profiles[citizenid] = loaded end

    return detached(profiles[citizenid])
end

---Writes a profile, then publishes it (cache, member caches, state bag, units push). Saves for one person
---run one at a time, and nothing is published unless the write succeeded (a failed write raises).
---@param citizenid string
---@param fields { callsign: string|false|nil, photo: string|false|nil }
---@param check fun(current: table): boolean?, string? Optional final check under the per-person save lock.
---@return { callsign: string?, photo: string? }?, string?
function units.saveProfile(citizenid, fields, check)
    return require('server.core.serial')('profile:' .. citizenid, function()
        local p = units.profile(citizenid)

        if check then
            local ok, reason = check(p)
            if not ok then return nil, reason end
        end
        if fields.callsign ~= nil then p.callsign = fields.callsign or nil end
        if fields.photo ~= nil then p.photo = fields.photo or nil end

        -- Never upsert the callsign: with the unique callsign index an upsert can update ANOTHER citizen's row.
        -- The row insert only names the primary key; the citizen-keyed UPDATE raises "Duplicate entry" on a clash.
        if not MySQL.query.await('INSERT INTO blue_mdt_profiles (citizenid) VALUES (?) ON DUPLICATE KEY UPDATE citizenid = citizenid', { citizenid })
            or not MySQL.query.await('UPDATE blue_mdt_profiles SET callsign = ?, photo = ? WHERE citizenid = ?', { p.callsign, p.photo, citizenid }) then
            error('profile write failed')
        end
        profiles[citizenid] = p
        -- Display-only: member caches hold callsign/photo too. No actor or room invalidation needed.
        require('server.core.members').forget(citizenid)

        local src = actor.sourceOf(citizenid)
        if src then Player(src).state:set('mdtCallsign', p.callsign, true) end

        units.changed(citizenid)
        return detached(p)
    end)
end

---Show a person's job title on duty. Permission role names stay in access management.
---@param a MdtActor
---@param deptId integer?
---@return string?
function units.rankName(a, deptId)
    local m = deptId and a.memberships[deptId]
    if not m then return nil end
    local dept = departments.get(deptId)
    if dept and dept.roleBased then
        if m.viaJob and a.gradeLabel and a.gradeLabel ~= '' then return a.gradeLabel end
        return dept.short
    end

    local best

    for roleId in pairs(m.roles) do
        local role = departments.role(roleId)
        if role and (not best or role.rank > best.rank) then best = role end
    end

    return best and best.name or a.gradeLabel
end

---@param a MdtActor
---@return string
function units.statusOf(a)
    if #a.departments == 0 then return 'offduty' end

    local s = status[a.citizenid]
    return s and s.status or 'available'
end

---@param a MdtActor
---@return table
function units.view(a)
    local p = units.profile(a.citizenid)
    local dept = departments.get(a.primary)

    return {
        source = a.source,
        citizenid = a.citizenid,
        name = a.name,
        callsign = p.callsign,
        photo = p.photo,
        status = units.statusOf(a),
        statusAt = status[a.citizenid] and status[a.citizenid].at or nil,
        department = a.primary,
        departmentShort = dept and dept.short or nil,
        colour = dept and dept.colour or nil,
        rank = units.rankName(a, a.primary),
        departments = a.departments,
    }
end

---Every unit on duty, optionally only those in one of `deptIds`.
---@param deptIds integer[]?
---@return table[]
function units.list(deptIds)
    local wanted

    if deptIds then
        wanted = {}
        for i = 1, #deptIds do wanted[deptIds[i]] = true end
    end

    local out = {}

    -- Server ids only: GetQBPlayers would copy every Player object across the export boundary.
    for _, id in ipairs(GetPlayers()) do
        local a = actor.get(tonumber(id))

        if a and #a.departments > 0 then
            local include = not wanted

            if wanted then
                for i = 1, #a.departments do
                    if wanted[a.departments[i]] then
                        include = true
                        break
                    end
                end
            end

            if include then out[#out + 1] = units.view(a) end
        end
    end

    table.sort(out, function(x, y) return (x.callsign or x.name) < (y.callsign or y.name) end)

    return out
end

---@param a MdtActor
function units.visible(a)
    local access = require 'server.core.access'
    if not access.can(a, 'units.view', nil, { silent = true }) then return {} end
    local rows = units.list(a.superadmin and nil or actor.granting(a, 'units.view'))
    return access.filter(a, 'officers.view', 'officer', rows, 'citizenid')
end

-- An inbound change only publishes the MDT mirror. Never write it back to dispatch.
local incoming = { out = 'offduty', transporting = 'busy', hospital = 'onscene',
    enroute = 'enroute', onscene = 'onscene', busy = 'busy', available = 'available' }

local function publish(a, value)
    status[a.citizenid] = { status = value, at = os.time() }
    Player(a.source).state:set('mdtStatus', value, true)
    units.changed(a.citizenid)

    return true
end

function units.setStatus(a, value)
    if not STATUSES[value] then return false end
    if a.onduty and GetResourceState('blue_dispatch') == 'started' then
        local dept = departments.get(a.primary)
        local ems = dept and dept.type == 'ems' and a.job ~= 'hospital'
        local mapped = value == 'offduty' and 'out' or (ems and value == 'busy' and 'transporting' or value)
        local ok, accepted = pcall(function() return exports.blue_dispatch:SetStatus(a.source, mapped) end)
        if not actor.current(a) then return false end
        if ok and accepted == false and dept and (dept.type == 'ems' or dept.type == 'police') then return false end
    end
    return publish(a, value)
end

-- Player bags are writable by their owner. The bag signals a refresh only.
-- Resolve the server's authoritative status, including after either script restarts.
local function refreshDispatch(src)
    if GetResourceState('blue_dispatch') ~= 'started' then return end
    local ok, list = pcall(function() return exports.blue_dispatch:OnDuty() end)
    if not ok or type(list) ~= 'table' then return end
    for _, unit in ipairs(list) do
        if not src or src == unit.src then
            local a, value = actor.get(unit.src), incoming[unit.status]
            if a and a.onduty and #a.departments > 0 and a.citizenid == unit.citizenid and value
                and (units.statusOf(a) ~= value or Player(unit.src).state.mdtStatus ~= value) then
                publish(a, value)
            end
        end
    end
end

if AddStateBagChangeHandler then
    local queued = false
    AddStateBagChangeHandler('dispatchStatus', nil, function(bag)
        if queued or not bag:match('^player:%d+$') then return end
        queued = true
        SetTimeout(100, function() queued = false; refreshDispatch() end)
    end)
    AddEventHandler('onServerResourceStart', function(resource)
        if resource == 'blue_dispatch' or resource == GetCurrentResourceName() then
            SetTimeout(1500, function() refreshDispatch() end)
        end
    end)
end

local pending, changed, all = false, {}, false

---Queues one 'units.changed' push.
function units.changed(citizenid)
    if citizenid then changed[citizenid] = true else all = true end
    if pending then return end
    pending = true

    SetTimeout(500, function()
        pending = false
        local ids = {}
        for cid in pairs(changed) do ids[#ids + 1] = cid end
        local data = { ids = ids, all = all }
        changed, all = {}, false
        api.broadcast('units.changed', data, function(a)
            return require('server.core.access').can(a, 'units.view', nil, { silent = true })
        end)
    end)
end

actor.onInvalidate(function(src)
    if actor.isBrowser(src) then return end
    if not src then return units.changed() end

    SetTimeout(0, function()
    local a = actor.get(src)

    if a then
        local value = units.statusOf(a)
        Player(src).state:set('mdtStatus', value, true)

        if #a.departments > 0 and not status[a.citizenid] then status[a.citizenid] = { status = 'available', at = os.time() } end
        if #a.departments == 0 then status[a.citizenid] = nil end

        Player(src).state:set('mdtCallsign', units.profile(a.citizenid).callsign, true)
    end

    units.changed(a and a.citizenid)
    end)
end)

return units
