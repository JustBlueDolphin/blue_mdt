-- The tablet prop and idle animation while the MDT is open.
local config = require('config.shared').tablet

local tablet = {}

local prop
local wanted = false

function tablet.start()
    if not config.enabled or prop or cache.vehicle then return end

    local ped = cache.ped
    wanted = true

    lib.requestAnimDict(config.dict)
    local model = lib.requestModel(config.model)

    -- Loading takes a moment: the MDT may be closed by now, or a second key press was faster.
    if not wanted or prop then
        SetModelAsNoLongerNeeded(model)
        RemoveAnimDict(config.dict)
        return
    end

    prop = CreateObject(model, 0.0, 0.0, 0.0, true, true, false)
    AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, 60309), 0.03, 0.002, -0.0, 10.0, 160.0, 0.0, true, false, false, false, 2, true)
    SetModelAsNoLongerNeeded(model)

    TaskPlayAnim(ped, config.dict, config.clip, 3.0, 3.0, -1, 49, 0, false, false, false)
    RemoveAnimDict(config.dict)
end

function tablet.stop()
    wanted = false
    if not prop then return end

    StopAnimTask(cache.ped, config.dict, config.clip, 1.0)
    DeleteEntity(prop)
    prop = nil
end

AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource then tablet.stop() end
end)

return tablet
