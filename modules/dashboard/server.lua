-- Dashboard: the figures at the top (each provided by the module that owns the data) and the units on duty.
local mdt = require 'server.mdt'

mdt.permission('dashboard.view', 'Open the dashboard', 'See the dashboard figures and the units on duty.', {
    category = 'General', default = { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 },
})

-- The slots. Modules fill them with mdt.stats.provide(key, fn); until then they show "not installed".
mdt.stats.define('reports.week', { label = 'Reports this week', order = 10 })
mdt.stats.define('units.active', { label = 'Active units', order = 20, tone = 'green' })
mdt.stats.define('warrants.open', { label = 'Open warrants', order = 30, tone = 'red' })
mdt.stats.define('bolos.open', { label = 'Open BOLOs', order = 40, tone = 'amber' })

---@param list table[]
local function unitStat(list)
    local free = 0

    for _, unit in ipairs(list) do
        if unit.status == 'available' then free = free + 1 end
    end

    return { value = #list, hint = ('%d available'):format(free) }
end

mdt.stats.provide('units.active', function(a) return unitStat(mdt.units.visible(a)) end)

mdt.callback('dashboard.overview', { read = true, perm = 'dashboard.view' }, function(a)
    -- Other providers can await. Read and filter units once, after they finish.
    local stats, active = mdt.stats.collect(a, 'units.active')
    local units = mdt.units.visible(a)

    if active then
        local figure = unitStat(units)
        active.value, active.hint = figure.value, figure.hint
    end

    return { stats = stats, units = units }
end)

require 'modules.dashboard.providers'
require 'modules.dashboard.seen'

mdt.callback('dashboard.work', { perm = 'dashboard.view', read = true, maxBytes = 128 }, function(a, data)
    local since = mdt.validate.int(data.since, 0, 4294967295)
    if not since then return nil, 'bad_request' end
    return require('modules.dashboard.work').collect(a, math.min(since, os.time()))
end)
