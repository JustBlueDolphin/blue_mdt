-- Made with AI. Group only the MDT's own controls, leaving FiveM's key mapping intact.
local function grouped(command, binding)
    if GetResourceState('blue_keybinds') ~= 'started' then return false end
    local ok, registered = pcall(function()
        return exports.blue_keybinds:register(GetCurrentResourceName(), command,
            binding.description, 'keyboard', binding.defaultKey)
    end)
    return ok and registered ~= false
end

return function(binding)
    -- Keep the same press/release command names so existing remaps still apply.
    local press, release = '+' .. binding.name, '-' .. binding.name
    if not grouped(press, binding) then return lib.addKeybind(binding) end

    local control = joaat(press) | 0x80000000
    binding.isPressed = false
    RegisterCommand(press, function()
        if IsPauseMenuActive() then return end
        local ok, taken = pcall(function() return exports.blue_keybinds:isTaken(control) end)
        if ok and taken then return end
        binding.isPressed = true
        binding:onPressed()
    end, false)
    RegisterCommand(release, function()
        binding.isPressed = false
    end, false)
    SetTimeout(500, function()
        TriggerEvent('chat:removeSuggestion', '/' .. press)
        TriggerEvent('chat:removeSuggestion', '/' .. release)
    end)
    return binding
end
