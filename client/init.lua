if not lib.checkDependency('ox_lib', '3.30.0', true) then return end

local config = require 'config.shared'
local addKeybind = require 'client.keybinds'
local nui = require 'client.nui'
local tablet = require 'client.tablet'

require 'client.docs'

local ERRORS <const> = {
    no_access = 'You have no MDT access.',
    off_duty = 'Go on duty to use the MDT.',
    starting = 'The MDT is still starting.',
}

---Opens the MDT, or the civilian portal when `public` is set. Opens on `page` when given.
---@param public boolean?
---@param page { page: string, params: table? }?
local function open(public, page)
    if nui.mode() or IsPauseMenuActive() then return end

    local name = public and 'mdt.publicSession' or 'mdt.session'
    local answered, result = pcall(lib.callback.await, 'blue_mdt:' .. name, false, {})
    if not answered then result = nil end

    if not result or not result.ok then
        lib.notify({ title = 'MDT', description = ERRORS[result and result.error] or 'The MDT could not open.', type = 'error' })
        return
    end

    result.data.page = page
    nui.open(public and 'public' or 'mdt', result.data)
    if not public then tablet.start() end
end

AddEventHandler('blue_mdt:client:closed', tablet.stop)

addKeybind({
    name = 'blue_mdt_open',
    description = 'Open MDT',
    defaultKey = config.keybind,
    onPressed = function() open(false) end,
})

RegisterCommand(config.command, function() open(false) end, false)

exports('Open', function(page) open(false, page) end)
exports('OpenPortal', function(page) open(true, page) end)
exports('Close', nui.close)
exports('IsOpen', function() return nui.mode() ~= nil end)

-- Feature modules with a client half: modules/<name>/client.lua.
for _, name in ipairs(require 'config.modules') do
    if LoadResourceFile(cache.resource, ('modules/%s/client.lua'):format(name)) then
        local ok, err = pcall(require, ('modules.%s.client'):format(name))
        if not ok then lib.print.error(('module %s client failed: %s'):format(name, err)) end
    end
end
