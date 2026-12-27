-- Made with AI. Keep Blue-Box mappings grouped when the helper is running.
-- Load before ox_lib so the helper only handles registration, never commands.
if GetResourceState('blue_keybinds') ~= 'started' then return end

local native = RegisterKeyMapping
local resource = GetCurrentResourceName()

function RegisterKeyMapping(command, description, mapper, key)
    local ok, registered = pcall(function()
        return exports.blue_keybinds:register(resource, command, description, mapper, key)
    end)
    if not ok or registered == false then return native(command, description, mapper, key) end
end
