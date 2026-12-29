local mdt = require 'server.mdt'
local common = require 'modules.records.common'
local v = mdt.validate

local function usable(a, id)
    if not id then return false, 'bad_request' end
    local ref = { type = 'report', id = id }
    if not mdt.can(a, 'reports.view', ref) or not mdt.can(a, 'reports.edit', ref) then return false, 'no_permission' end
    return common.reportContent(id)
end

local function playerPed(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 and DoesEntityExist(ped) then return ped end
end

-- OneSync positions and dimensions only. Never accept another player's source,
-- coordinates, routing bucket, registration or vehicle network ID from NUI.
local function neighbours(a)
    local mine = playerPed(a.source)
    if not mine then return {} end
    local here, bucket = GetEntityCoords(mine), GetPlayerRoutingBucket(a.source)
    local car = GetVehiclePedIsIn(mine, false)
    local people = {}
    for _, player in ipairs(GetPlayers()) do
        local src = tonumber(player)
        if src and src ~= a.source and GetPlayerRoutingBucket(src) == bucket then
            local ped = playerPed(src)
            if ped then
                local p = GetEntityCoords(ped)
                local d = (p.x-here.x)^2 + (p.y-here.y)^2 + (p.z-here.z)^2
                if d <= 100 then
                    local actor = mdt.actor(src)
                    if actor then
                        people[#people+1] = { id = actor.citizenid, distance = math.sqrt(d),
                            partner = actor.onduty and #actor.departments > 0 and car ~= 0 and GetVehiclePedIsIn(ped, false) == car }
                    end
                end
            end
        end
    end
    table.sort(people, function(x,y) return x.distance < y.distance end)
    while #people > 16 do table.remove(people) end
    return people
end

mdt.callback('records.nearby', { perm = 'reports.edit', read = true }, function(a, data)
    local id = v.id(data.id)
    local ok, err = usable(a, id)
    if not ok then return nil, err end
    local candidates, officers = neighbours(a), {}
    if mdt.can(a, 'officers.view') then
        officers[1] = { id = a.citizenid }
        for _, candidate in ipairs(candidates) do
            if candidate.partner then officers[#officers+1] = { id = candidate.id } end
        end
        officers = mdt.filter(a, 'officers.view', 'officer', officers)
    end
    local people = {}
    if mdt.can(a, 'people.view') then
        for _, row in ipairs(mdt.filter(a, 'people.view', 'person', candidates)) do
            people[#people+1] = { id = row.id, metres = math.floor(row.distance + 0.5) }
        end
    end
    ok, err = usable(a, id)
    if not ok then return nil, err end
    return { people = people, officers = officers }
end)

-- Where the officer stands, for the location of a report they are writing.
mdt.callback('records.here', { perm = 'reports.view', read = true }, function(a)
    local ped = playerPed(a.source)
    local street = ped and common.street(a.source, GetEntityCoords(ped))
    if not street then return nil, 'no_location' end
    return { location = street }
end)

local function ahead(a)
    local ped = playerPed(a.source)
    if not ped then return end
    local own = GetVehiclePedIsIn(ped, false)
    local origin = own ~= 0 and own or ped
    local here, angle = GetEntityCoords(origin), math.rad(GetEntityHeading(origin))
    local bucket, best, distance = GetPlayerRoutingBucket(a.source), nil, 225
    for _, car in ipairs(GetAllVehicles()) do
        if car ~= own and DoesEntityExist(car) and GetEntityRoutingBucket(car) == bucket then
            local p = GetEntityCoords(car)
            local x, y, z = p.x-here.x, p.y-here.y, p.z-here.z
            local d = x*x+y*y+z*z
            if d <= distance and math.abs(z) < 4 and y*math.cos(angle)-x*math.sin(angle) > 0.86*math.sqrt(d) then
                best, distance = car, d
            end
        end
    end
    if best then
        local plate = v.text(GetVehicleNumberPlateText(best), 12)
        if plate then return plate:upper(), best end
    end
end

-- The plate is an observation. Only a matching entity registration can bind
-- the report to a specific vehicle across subsequent plate changes.
local function vehicleRecord(a, entity, plate)
    if GetResourceState('blue_vin') ~= 'started' then return end
    local ok, vin = pcall(function()
        local id = exports.blue_vin:GetEntityVin(entity)
        if type(id) ~= 'string' or #id ~= 17 or not id:match('^%w+$') then return end
        local record = exports.blue_vin:GetRecord(id)
        if not record or record.scratched or record.status == 'scratched' or record.status == 'scrapped'
            or (record.vin and record.vin ~= id) or (v.text(record.plate, 12) or ''):upper() ~= plate then return end
        return id
    end)
    if ok and vin and mdt.can(a, 'vehicle.view', { type = 'vehicle', id = 'v:' .. vin }, { silent = true }) then
        return 'v:' .. vin
    end
end

mdt.callback('records.reports.front', { perm = 'reports.edit' }, function(a, data)
    local id = v.id(data.id)
    if not id then return nil, 'bad_request' end
    return mdt.records.lock('report', id, function()
        local ok, why = usable(a, id)
        if not ok then return nil, why end
        if not mdt.can(a, 'vehicle.view') then return nil, 'no_permission' end
        local plate, vehicle = ahead(a)
        if not plate then return nil, 'no_vehicle_ahead' end
        local record = vehicleRecord(a, vehicle, plate)
        local saved, err = mdt.records.update(a, 'report', id, {
            { query = "UPDATE blue_mdt_reports SET vehicle_plate=?,vehicle_model=NULL,vehicle_record=NULLIF(?,'') WHERE id=?", values = { plate, record or '', id } },
        }, { check = function(live)
            local allowed, problem = usable(live, id)
            if not allowed or not mdt.can(live, 'vehicle.view') then return false, problem or 'no_permission' end
            if record and vehicleRecord(live, vehicle, plate) ~= record then return false, 'no_vehicle_ahead' end
            local now, current = ahead(live)
            return now == plate and current == vehicle, 'no_vehicle_ahead'
        end })
        if not saved then return nil, err end
        common.history(a, 'report', id, 'reports.edit', {}, { plate = plate }, 'Vehicle observed', { plate = plate })
        common.changed('report', id, 'reports.view')
        return { plate = plate }
    end)
end)

-- Only the author's reusable, unguarded heading. Never copy linked identities,
-- charge rows, narrative, dispatch metadata, evidence or a sealed source.
mdt.callback('records.reports.last', { perm = 'reports.create', read = true }, function(a)
    if not mdt.can(a, 'reports.view') then return nil, 'no_permission' end
    local row = MySQL.single.await([[SELECT x.id,x.title,x.kind,x.location FROM blue_mdt_reports x
        JOIN blue_mdt_records r ON r.record_type='report' AND r.record_id=x.id
        WHERE x.author=? AND r.visibility IN ('internal','public') AND x.dispatch_id IS NULL
        AND NOT EXISTS (SELECT 1 FROM blue_mdt_record_tags rt WHERE rt.record_type='report' AND rt.record_id=x.id)
        ORDER BY x.created_at DESC,x.number DESC LIMIT 1]], { a.citizenid })
    if not row then return nil, 'not_found' end
    local env = mdt.records.envelope('report', row.id)
    if not env or (env.visibility ~= 'internal' and env.visibility ~= 'public') or #(env.tags or {}) > 0
        or not mdt.can(a, 'reports.view', env) then return nil, 'restricted' end
    return { title = row.title, kind = row.kind, location = row.location or '' }
end)
