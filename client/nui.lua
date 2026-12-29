-- The NUI bridge. The page calls server callbacks through one NUI callback, `call`, which forwards
-- { name, data } to lib.callback 'blue_mdt:<name>'. The server checks everything; this side only relays.
local nui = {}

---@type 'mdt'|'public'|nil
local mode
local openGeneration = 0

---@param action string
---@param data any
function nui.send(action, data)
    SendNUIMessage({ action = action, data = data })
end

---@return 'mdt'|'public'|nil
function nui.mode()
    return mode
end

---@param name string
---@param handler fun(data: any): any
function nui.on(name, handler)
    RegisterNUICallback(name, function(data, cb)
        local ok, result = pcall(handler, data)
        if not ok then
            cb({ ok = false, error = 'no_response' })
            return
        end
        cb(result == nil and 1 or result)
    end)
end

---Opens the page in a mode with the session the server returned.
---@param newMode 'mdt'|'public'
---@param session table
function nui.open(newMode, session)
    openGeneration = openGeneration + 1
    mode = newMode
    SetNuiFocus(true, true)
    nui.send('open', { mode = newMode, session = session, page = session.page })
    TriggerEvent('blue_mdt:client:opened', newMode)
end

local function finishClose()
    SetNuiFocus(false, false)
    if not mode then return end

    local was = mode
    mode = nil
    SetNuiFocus(false, false)
    nui.send('close')
    lib.callback('blue_mdt:mdt.close', false, function() end)
    TriggerEvent('blue_mdt:client:closed', was)
end

-- A native Close export can reach an unresponsive page. Acknowledge the
-- request before showing any prompt so a slow decision never discards edits.
local review = 0
local function watchClose(ticket)
    local closingGeneration = openGeneration
    SetTimeout(3000, function()
        if mode and openGeneration == closingGeneration and (not ticket or ticket == review) then
            lib.notify({ description = 'MDT closed. Unsent edits may have been discarded.', type = 'error' })
            finishClose()
        end
    end)
end

function nui.close()
    if not mode then return end
    review = review + 1
    watchClose(review)
    nui.send('requestClose', { ticket = review })
end

nui.on('closeReview', function(data)
    if data and data.ticket == review then review = review + 1 end
    return true
end)

nui.on('requestClose', function()
    if not mode then return false end
    review = review + 1
    watchClose()
    return true
end)
nui.on('close', finishClose)
RegisterNetEvent('blue_mdt:client:logout', function()
    local was = mode
    mode = nil
    SetNuiFocus(false, false)
    nui.send('close')
    nui.send('shiftEnded')
    -- Lets the tablet prop and anim go. No mdt.close callback: the server already ended the session.
    if was then TriggerEvent('blue_mdt:client:closed', was) end
end)

RegisterNetEvent('QBCore:Client:SetDuty', function(onduty)
    if onduty == false then nui.send('shiftEnded') end
end)

nui.on('call', function(data)
    if not mode or type(data) ~= 'table' or type(data.name) ~= 'string' or not data.name:match('^[%w_]+%.[%w_%.]+$') then
        return { ok = false, error = 'bad_request' }
    end

    return lib.callback.await('blue_mdt:' .. data.name, false, data.data) or { ok = false, error = 'no_response' }
end)

nui.on('getConfig', function()
    local shared = require 'config.shared'

    return {
        primaryColor = GetConvar('ox:primaryColor', 'blue'),
        primaryShade = GetConvarInt('ox:primaryShade', 8),
        statuses = shared.statuses,
        clock = shared.clock,
        dateOrder = shared.dateOrder,
        callsignLength = shared.callsign.maxLength,
    }
end)

RegisterNetEvent('blue_mdt:client:push', function(event, data)
    if mode then nui.send('push', { event = event, data = data }) end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource and mode then SetNuiFocus(false, false) end
end)

return nui
