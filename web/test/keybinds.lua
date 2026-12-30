-- Made with AI. From the resource root, run lua5.4 web/test/keybinds.lua
local loadfile = assert(_G.loadfile, 'run this test in standalone Lua 5.4')

local function exercise(mode)
    local commands, suggestions = {}, {}
    local paused, taken, presses, fallback, registrations = false, false, 0, 0, 0
    local function native() error('only ox_lib or blue_keybinds should map keys') end
    local helper = {}
    function helper:register(owner, command, label, mapper, key)
        registrations = registrations + 1
        if mode == 'unavailable' then error('resource stopping') end
        if mode == 'declined' then return false end
        assert(owner == 'blue_mdt' and command == '+blue_mdt_open')
        assert(label == 'Open MDT' and mapper == 'keyboard' and key == 'F11')
        -- The helper returns nil on success.
    end
    function helper:isTaken(hash)
        assert(hash == (123 | 0x80000000))
        return taken
    end
    local env = setmetatable({
        exports = { blue_keybinds = helper },
        lib = { addKeybind = function(data) fallback = fallback + 1; return data end },
        GetCurrentResourceName = function() return 'blue_mdt' end,
        GetResourceState = function(name)
            assert(name == 'blue_keybinds')
            return mode == 'absent' and 'missing' or 'started'
        end,
        joaat = function(command) assert(command == '+blue_mdt_open'); return 123 end,
        IsPauseMenuActive = function() return paused end,
        RegisterCommand = function(name, fn, restricted)
            assert(not restricted and not commands[name])
            commands[name] = fn
        end,
        SetTimeout = function(_, fn) fn() end,
        TriggerEvent = function(event, command)
            assert(event == 'chat:removeSuggestion')
            suggestions[command] = true
        end,
    }, {
        __index = { RegisterKeyMapping = native, pcall = pcall },
        __newindex = function(_, name) error('unexpected global override of ' .. name) end,
    })
    local register = assert(loadfile('client/keybinds.lua', 't', env))()
    local binding = register({
        name = 'blue_mdt_open', description = 'Open MDT', defaultKey = 'F11',
        onPressed = function(self) assert(self.isPressed); presses = presses + 1 end,
    })
    assert(env.RegisterKeyMapping == native and binding.name == 'blue_mdt_open')
    assert(registrations == (mode == 'absent' and 0 or 1))
    if mode ~= 'grouped' then
        assert(fallback == 1 and not next(commands), 'ox_lib handles the fallback exactly once')
        return
    end
    assert(fallback == 0 and suggestions['/+blue_mdt_open'] and suggestions['/-blue_mdt_open'])
    local press, release = commands['+blue_mdt_open'], commands['-blue_mdt_open']
    paused = true
    press()
    assert(presses == 0 and not binding.isPressed, 'ignore presses while paused')
    paused, taken = false, true
    press()
    assert(presses == 0 and not binding.isPressed, 'ignore a key taken by another binding')
    taken = false
    press()
    assert(presses == 1 and binding.isPressed)
    paused = true
    release()
    assert(not binding.isPressed, 'releasing a held binding always clears it')
end

for _, mode in ipairs({ 'grouped', 'absent', 'declined', 'unavailable' }) do exercise(mode) end
print('Keybind tests passed')
