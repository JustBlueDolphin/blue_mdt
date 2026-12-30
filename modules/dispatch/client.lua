local nui = require 'client.nui'
local addKeybind = require 'client.keybinds'
local popup, seen, blips, points = nil, {}, {}, {}
local opened, seeded, dirty = false, false, true
local calls, zones, alerts = {}, {}, {}
local permitted, blocked, sessionDirty, lastDuty = false, false, true, nil
local nextPoll = 0
local generation = 0
local function rearm()
    generation = generation + 1
    sessionDirty = true; blocked = false; dirty = true
end
-- blue_dispatch owns the G / H popups, call blips and polling when it runs; this module stands down then.
local function standDown() return GetResourceState('blue_dispatch') == 'started' end
local function clear()
    popup = nil
    seen = {}
    calls = {}; zones = {}; seeded = false; dirty = false
    alerts = {}
    for _, blip in pairs(blips) do RemoveBlip(blip) end
    blips = {}
    for _, point in ipairs(points) do point:remove() end
    points = {}
end
local function request(name, data, silent)
    local result = lib.callback.await('blue_mdt:dispatch.' .. name, false, data or {})
    if not result or not result.ok then
        if not silent then lib.notify({ description = 'Dispatch: ' .. tostring(result and result.error or 'Request failed. Try again.'), type = 'error' }) end
        return nil, result and result.error or 'no_response'
    end
    return result.data
end
local function notifyCall(call)
    if opened then return end
    popup = call
    local dist = #(GetEntityCoords(cache.ped) - vec3(call.x, call.y, call.z))
    lib.notify({ id = 'blue_mdt_dispatch', title = ('%s | P%d'):format(call.code, call.priority),
        description = ('%s\n%.0f m away | G: waypoint | Hold H: %s'):format(call.title, dist, call.pending and 'accept' or 'respond'),
        duration = 8000, position = 'top-right' })
    SetTimeout(8000, function() if popup == call then popup = nil end end)
end
RegisterNetEvent('blue_mdt:dispatch:waypoint', function(coords)
    if source ~= 65535 then return end
    SetNewWaypoint(coords.x, coords.y)
end)
addKeybind({ name = 'blue_mdt_dispatch_waypoint', description = 'Dispatch: waypoint to latest call', defaultKey = 'G',
    onPressed = function()
        if standDown() then return end
        if popup and not opened then request(popup.pending and 'alertWaypoint' or 'waypoint', { id = popup.id }) end
    end,
})
addKeybind({ name = 'blue_mdt_dispatch_accept', description = 'Dispatch: respond to latest call', defaultKey = 'H',
    onPressed = function(self)
        if standDown() then return end
        local call = popup
        Wait(650)
        if self.isPressed and popup == call and popup and not opened and request(popup.pending and 'accept' or 'attach', { id = popup.id, detach = false }) then
            lib.notify({ description = call.pending and 'Alert accepted.' or 'Attached to call.', type = 'success' })
            popup = nil
        end
    end,
})
AddEventHandler('blue_mdt:client:opened', function(mode) opened = mode ~= nil; popup = nil; rearm() end)
AddEventHandler('blue_mdt:client:closed', function(mode) if mode then opened = false end end)
RegisterNetEvent('blue_mdt:client:logout', function() clear(); permitted = false; rearm() end)
RegisterNetEvent('blue_mdt:client:push', function(event)
    if source == 65535 and (event == 'policy.changed' or event == 'session.changed') then clear(); rearm() end
end)
local function draw()
    local visible = {}; for id, call in pairs(calls) do visible[id] = call end
    for id, alert in pairs(alerts) do visible[id] = alert end
    for id, call in pairs(visible) do
        local blip = blips[id]
        if not blip then
            blip = AddBlipForCoord(call.x, call.y, call.z)
            SetBlipSprite(blip, 161); SetBlipAsShortRange(blip, true); blips[id] = blip
        end
        SetBlipColour(blip, call.priority == 1 and 1 or 5)
        BeginTextCommandSetBlipName('STRING'); AddTextComponentString(call.code .. ': ' .. call.title); EndTextCommandSetBlipName(blip)
    end
    for id, blip in pairs(blips) do if not visible[id] then RemoveBlip(blip); blips[id] = nil end end
end
local function update(call)
    if call.status == 'closed' or call.status == 'stale' then
        calls[call.id] = nil
        if popup and popup.id == call.id then popup = nil end
        return
    end
    calls[call.id] = call
    if not seen[call.id] then
        seen[call.id] = true
        if seeded and not call.mine then notifyCall(call) end
    end
end
RegisterNetEvent('blue_mdt:dispatch:changed', function(data)
    if source ~= 65535 then return end
    local duty = LocalPlayer.state.mdtStatus
    if not duty or duty == 'offduty' or not permitted or blocked or standDown() then return end
    local ok, err = pcall(function()
        if data.deleted then calls[data.id] = nil else
            local call, reason = request('blip', { id = data.id }, true)
            if call then update(call)
            elseif reason == 'no_permission' or reason == 'not_found' or reason == 'restricted' then
                calls[data.id] = nil
                if popup and popup.id == data.id then popup = nil end
            end
        end
        draw()
    end)
    if not ok then lib.notify({ description = 'Dispatch update failed: ' .. tostring(err), type = 'error' }) end
end)
RegisterNetEvent('blue_mdt:dispatch:alert', function(alert)
    if source ~= 65535 or not permitted or blocked or standDown() then return end
    local duty = LocalPlayer.state.mdtStatus
    if not duty or duty == 'offduty' then return end
    if alert.deleted then
        alerts[alert.id] = nil
        if popup and popup.id == alert.id then popup = nil end
    else
        alerts[alert.id] = alert
        local ok = pcall(notifyCall, alert)
        if not ok then popup = nil end
    end
    draw()
end)
local function hasState() return popup or next(blips) or next(points) or next(calls) or next(alerts) end
CreateThread(function()
    local idle = 1000
    while true do
        Wait(idle)
        idle = 1000
        local ok = pcall(function()
            local duty = LocalPlayer.state.mdtStatus
            local changed = duty ~= lastDuty
            if changed then lastDuty = duty; rearm() end
            if standDown() then
                if hasState() then clear() end
                -- ask for a fresh session and snapshot if blue_dispatch stops later
                permitted = false; sessionDirty = true; dirty = true; idle = 5000
                return
            end
            -- Only clears when there is something left (a blip can land after going off duty), so no churn.
            if not duty or duty == 'offduty' then
                if changed or hasState() then clear() end
                permitted = false
                return
            end
            if sessionDirty then
                if not dirty and GetGameTimer() < nextPoll then return end
                nextPoll = GetGameTimer() + 60000
                sessionDirty = false
                local stamp = generation
                local result = lib.callback.await('blue_mdt:dispatch.session', false, {})
                if stamp ~= generation then return end
                if not result or not result.ok then
                    sessionDirty = true; dirty = false
                    return -- retry transient session failures at the slow fallback interval
                end
                permitted = result.data.view == true
                if not permitted then clear(); blocked = true; return end
            end
            if not permitted or blocked then return end
            if not dirty and GetGameTimer() < nextPoll then return end
            dirty = false; nextPoll = GetGameTimer() + 60000
            local fetched, page = {}, 1
            repeat
                local result, reason = request('list', { page = page, perPage = 50 }, true)
                if not result then
                    if reason == 'no_permission' or reason == 'restricted' then clear(); blocked = true end
                    return
                end -- retain last good state on transient failure
                for _, call in ipairs(result.rows or {}) do fetched[call.id] = call end
                page = page + 1
                if page > math.ceil((result.total or 0) / 50) then break end
            until page > 20 -- bounded snapshot, pushes supply subsequent calls
            for id in pairs(calls) do if not fetched[id] then calls[id] = nil end end
            for _, call in pairs(fetched) do update(call) end
            local pending = request('alerts', { page = 1, perPage = 50 }, true)
            if pending then
                alerts = {}
                for _, alert in ipairs(pending.rows or {}) do alerts[alert.id] = alert end
            end
            seeded = true
            draw()
            local map = request('zones', nil, true)
            if map and json.encode(map.zones or {}) ~= json.encode(zones) then
                zones = map.zones or {}
                for _, point in ipairs(points) do point:remove() end
                points = {}
                for _, zone in ipairs(zones) do
                    points[#points + 1] = lib.points.new({ coords = vec3(zone.coords.x, zone.coords.y, zone.coords.z), distance = zone.radius,
                        onEnter = function() lib.notify({ description = 'Entering patrol zone: ' .. zone.name }) end,
                        onExit = function() lib.notify({ description = 'Leaving patrol zone: ' .. zone.name }) end })
                end
            end
        end)
        if not ok then nextPoll = GetGameTimer() + 60000 end
    end
end)
-- NUI actions send record ids only. The server resolves coordinates and rights again.
nui.on('dispatchWaypoint', function(data)
    return request('waypoint', { id = type(data) == 'table' and data.id or nil }) or false
end)
AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource then clear() end
end)
