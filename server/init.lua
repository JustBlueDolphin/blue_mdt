if not lib.checkDependency('ox_lib', '3.30.0', true) then return end

local mdt = require 'server.mdt'
local migrate = require 'server.core.migrate'
local departments = require 'server.core.departments'
local permissions = require 'server.core.permissions'
local moduleList = require 'config.modules'

local resource = GetCurrentResourceName()

require 'server.core.callbacks'
local browser = require 'server.core.browser'

---Loads one module: its migrations, then its server.lua. A module that fails is skipped, the rest still load.
---@param name string
---@return boolean
local function loadModule(name)
    if not name:match('^[%w_]+$') then
        lib.print.error(('module name %s is not valid'):format(name))
        return false
    end

    if not LoadResourceFile(resource, ('modules/%s/server.lua'):format(name)) then
        lib.print.error(('module %s has no modules/%s/server.lua'):format(name, name))
        return false
    end

    if not migrate.run(name, ('modules/%s/sql'):format(name)) then
        lib.print.error(('module %s skipped: its migration failed'):format(name))
        return false
    end

    mdt.setModule(name)
    local ok, err = pcall(require, ('modules.%s.server'):format(name))
    mdt.setModule(nil)
    mdt.finishModule(ok)

    if not ok then
        lib.print.error(('module %s failed to load: %s'):format(name, err))
        return false
    end

    return true
end

CreateThread(function()
    if not migrate.run('core', 'sql') then
        lib.print.error('core migration failed; the MDT will not start')
        return
    end

    departments.seedIfEmpty()
    departments.reload()

    local loaded = {}

    for _, name in ipairs(moduleList) do
        if loadModule(name) then loaded[#loaded + 1] = name end
    end

    mdt.modules = loaded

    -- Job definitions exist before the directory is seeded. Payroll needs both the PD
    -- migration and the final job-to-department mappings before restoring any overrides.
    if mdt.loaded('pd') then require('modules.pd.pay').start() end

    if permissions.seedDefaults(departments) then departments.reload() end

    require('server.core.sharing').reload()
    require('server.core.tags').reload()

    mdt.ready = true
    browser.start()
    lib.print.info(('ready with modules: %s'):format(table.concat(loaded, ', ')))
end)

---Dispatch and other resources: blue_mdt:Alert(data) is handled by the dispatch module when installed.
exports('IsReady', function() return mdt.ready end)

---@param src integer
---@param permission string
---@param record table?
---@return boolean
exports('Can', function(src, permission, record)
    return (mdt.can(src, permission, record, { silent = true }))
end)
