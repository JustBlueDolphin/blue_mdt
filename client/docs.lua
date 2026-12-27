-- Live document relay: NUI <-> server. Updates are base64 Yjs; the server checks every one.
local nui = require 'client.nui'

nui.on('docAwareness', function(data)
    if type(data) ~= 'table' or type(data.room) ~= 'string' or type(data.update) ~= 'string' then return false end

    TriggerServerEvent('blue_mdt:docs:awareness', data.room, data.update)

    return true
end)

---@param kind string
---@param fields string[]
local function forward(kind, fields)
    RegisterNetEvent('blue_mdt:client:' .. kind, function(room, value, meta)
        nui.send('doc', { kind = kind, room = room, [fields[1]] = value, token = meta and meta.token, policy = meta and meta.policy })
    end)
end

forward('docUpdate', { 'update' })
forward('docAwareness', { 'update' })
forward('docState', { 'state' })
forward('docPresence', { 'members' })
forward('docAccess', { 'canEdit' })
forward('docClosed', { 'reason' })
forward('docReject', { 'reason' })
