if not lib.checkDependency('ox_lib', '3.30.0', true) then return end

local mdt = require 'server.mdt'
local migrate = require 'server.core.migrate'
local departments = require 'server.core.departments'
local permissions = require 'server.core.permissions'
local moduleList = require 'config.modules'

local resource = GetCurrentResourceName()

require 'server.core.callbacks'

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

local function initialise()
    assert(migrate.run('core', 'sql'), 'core migration failed')
    departments.seedIfEmpty()
    -- Complete each old department before anything can read a mixture of grades and role assignments.
    require('server.core.roleUpgrade').run()
    departments.reload()
    local lifecycle = require 'server.core.roleLifecycle'
    lifecycle.listen()
    lifecycle.reconcile()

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
end

CreateThread(function()
    departments.committed()
    local ok, why = pcall(departments.change, initialise)
    if not ok then
        lib.print.error(('MDT startup stopped with access closed: %s'):format(why))
        return
    end
    departments.published()
    mdt.ready = true
    require('server.core.roleLifecycle').watch()
    SetTimeout(1500, mdt.units.restoreDispatch)
    lib.print.info(('ready with modules: %s'):format(table.concat(mdt.modules, ', ')))
end)

---Dispatch and other resources: blue_mdt:Alert(data) is handled by the dispatch module when installed.
exports('IsReady', function() return mdt.ready end)
exports('DispatchFeatures', function() return mdt.dispatchLink.features(mdt) end)
exports('DispatchAccess', function(src) return mdt.dispatchLink.access(mdt, src) end)
require('server.core.actor').onInvalidate(function(src)
    if mdt.dispatchLink.enabled('permissions') then TriggerEvent('blue_mdt:dispatchAccessChanged', src) end
end)

---@param src integer
---@param permission string
---@param record table?
---@return boolean
exports('Can', function(src, permission, record)
    if not mdt.ready then return false end
    return (mdt.can(src, permission, record, { silent = true }))
end)
