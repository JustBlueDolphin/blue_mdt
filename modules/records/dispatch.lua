-- The board is authoritative for the call, the unit roster and current service.
local mdt = require 'server.mdt'
local common = require 'modules.records.common'
local v = mdt.validate
local config = require('config.server').dispatchIntegration or {}
local dispatch = { shared = config.shareReports ~= false }

-- Dispatch can restart with different settings while the MDT is still open.
function dispatch.allowed(name)
    return config.enabled ~= false and config[name] ~= false
        and (not mdt.dispatchLink or mdt.dispatchLink.allows(name))
end

local function visible(a, call)
    for _, cid in ipairs(call.units or {}) do
        if cid == a.citizenid then return true end
    end
    local ok, list = pcall(function() return exports.blue_dispatch:OnDuty() end)
    if ok and type(list) == 'table' then
        for _, unit in ipairs(list) do
            if unit.citizenid == a.citizenid and unit.src == a.source then
                local service = unit.service
                if service == 'dispatch' or service == call.service then return true end
                if (service == 'police' or service == 'ems') and call.shared == true
                    and (call.service == 'police' or call.service == 'ems') then return true end
                if service == 'hospital' and type(call.handover) == 'table' then return true end
                break
            end
        end
    end
    -- GetCall lists only current units on an active incident. A detached officer
    -- still has an assignment row until and after closure.
    local found, assigned = pcall(MySQL.scalar.await,
        'SELECT 1 FROM blue_dispatch_units WHERE call_id=? AND citizenid=? LIMIT 1', { call.id, a.citizenid })
    return found and assigned == 1
end

function dispatch.read(a, value, includeSelf)
    if not dispatch.allowed('reports') then return nil, 'dispatch_disabled' end
    local id = v.int(value, 1, 2147483647)
    if not id then return nil, 'bad_request' end
    if not a.onduty or not mdt.can(a, 'reports.view') then return nil, 'no_permission' end
    if GetResourceState('blue_dispatch') ~= 'started' then return nil, 'dispatch_unavailable' end
    local ok, call, service = pcall(mdt.dispatchLink.call, a, id, 'reports')
    if not ok then return nil, 'dispatch_unavailable' end
    if type(call) ~= 'table' or tonumber(call.id) ~= id or (not service and not visible(a, call)) then return nil, 'restricted' end
    local x, y = tonumber(call.x), tonumber(call.y)
    local when, code = common.time(call.created), v.text(call.code, 16)
    if not x or not y or not (math.abs(x) < 100000 and math.abs(y) < 100000) or not when or not code then
        return nil, 'bad_request'
    end
    -- The call shows every visible responder. A report reserves its first
    -- participant slot for its author, who may also be on the call.
    local units, seen = {}, {}
    if not includeSelf then seen[a.citizenid] = true end
    if mdt.can(a, 'officers.view') then
        for _, cid in ipairs(call.units or {}) do
            if v.citizenid(cid) and not seen[cid] and (includeSelf or #units < 39) then
                units[#units + 1] = { id = cid }
                seen[cid] = true
            end
        end
        units = mdt.filter(a, 'officers.view', 'officer', units)
    end
    if not mdt.current(a) or not mdt.can(a, 'reports.view') then return nil, 'no_permission' end
    local car = type(call.vehicle) == 'table' and call.vehicle or {}
    return {
        id = id, code = code, title = ('Call #%d · %s · %s'):format(id, code, v.text(call.title, 90) or 'Incident'),
        location = ('Dispatch GPS %.1f, %.1f'):format(x, y), at = { x = x, y = y, z = tonumber(call.z) or 0.0 },
        occurred = when, units = units, plate = v.text(car.plate, 12), model = v.text(car.model, 64),
        closed = call.status == 'closed',
    }
end

-- The same call with its street. The coordinates stay when the officer's game does not name them.
function dispatch.named(a, value, includeSelf)
    local call, err = dispatch.read(a, value, includeSelf)
    if not call then return nil, err end
    local at = call.at
    call.at = nil
    call.location = common.street(a.source, at) or call.location
    if not mdt.can(a, 'reports.view') then return nil, 'no_permission' end
    return call
end

-- Earlier versions allowed one report per author. Use the oldest surviving
-- report for the call without merging or deleting any older records.
function dispatch.first(id)
    return MySQL.scalar.await('SELECT id FROM blue_mdt_reports WHERE dispatch_id=? ORDER BY number LIMIT 1', { id })
end

function dispatch.existing(a, id)
    local report
    if dispatch.shared then
        report = dispatch.first(id)
    else
        report = MySQL.scalar.await('SELECT id FROM blue_mdt_reports WHERE dispatch_id=? AND author=?', { id, a.citizenid })
    end
    if not report then return end
    if not mdt.can(a, 'reports.view', { type = 'report', id = report }) then
        return nil, dispatch.shared and 'shared_report_restricted' or 'restricted'
    end
    return { id = report }
end

-- Updates belong to Dispatch. Never copy them into the narrative, local history
-- or another reader's session. The board applies its own viewer checks as well.
function dispatch.updates(a, id)
    local ok, rows, state = pcall(function() return exports.blue_dispatch:GetCallUpdates(a.source, id) end)
    if ok and not rows and (state == 'restricted' or state == 'no_permission') then return nil, state end
    if not ok or type(rows) ~= 'table' then return nil, 'dispatch_unavailable' end
    local updates = {}
    for i = math.max(1, #rows - 99), #rows do
        local row = rows[i]
        if type(row) == 'table' then
            local at, text = v.int(row.at, 1), v.text(row.text, 2000)
            if at and text then
                updates[#updates + 1] = { at = at, text = text, by = v.text(row.by, 100), kind = v.text(row.kind, 40) }
            end
        end
    end
    if type(state) ~= 'table' then state = {} end
    return { updates = updates, total = v.int(state.total, #updates) or #updates, closed = state.status == 'closed' }
end

mdt.callback('records.dispatch.get', { perm = 'reports.view', read = true }, function(a, data)
    local call, err = dispatch.named(a, data.id, true)
    if not call then return nil, err end
    local existing, why = dispatch.existing(a, call.id)
    if existing then call.reportId = existing.id end
    if why == 'shared_report_restricted' then call.reportRestricted = true end
    return call
end)

-- References store only a number. Lookup checks service or assignment before
-- offering a chip. Resolving an existing chip never supplies a title or address.
mdt.record('dispatch_call', {
    label = 'Dispatch call', permission = 'reports', icon = 'file', prefix = '#',
    route = { page = 'dispatch-call', param = 'id' },
    search = function(a, query)
        local id = query:lower():match('^call%s*#?(%d+)$') or query:match('^(%d+)$')
        local call = id and dispatch.read(a, id)
        return call and { { id = tostring(call.id), title = call.title } } or {}
    end,
    envelopes = function(ids)
        local out, numbers = {}, {}
        if not dispatch.allowed('reports') or GetResourceState('blue_dispatch') ~= 'started' then return out end
        for _, id in ipairs(ids) do
            local number = v.int(id, 1, 2147483647)
            if number then numbers[#numbers + 1] = number end
        end
        if #numbers > 0 then
            local ok, rows = pcall(MySQL.query.await, 'SELECT id FROM blue_dispatch_calls WHERE id IN (?)', { numbers })
            if ok then
                for _, row in ipairs(rows or {}) do out[tostring(row.id)] = { visibility = 'internal' } end
            end
        end
        return out
    end,
    info = function(ids)
        local out = {}
        for _, id in ipairs(ids) do out[tostring(id)] = { title = 'Dispatch call #' .. id } end
        return out
    end,
})

return dispatch
