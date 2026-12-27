local mdt = require 'server.mdt'
local policy = require 'modules.dispatch.policy'
local settings = require 'modules.dispatch.settings'
local v = mdt.validate
local idleSql = "(c.status <> 'closed' AND c.updated_at < TIMESTAMPADD(MINUTE, -COALESCE(JSON_VALUE(ds.payload,'$.idleMinutes'),60), NOW()))"
local statuses = { open = true, responding = true, onscene = true, closed = true }
local serial, limits, dedupe, viewAudit = {}, {}, {}, {}
local configCache, playerLimits = {}, {}

for _, action in ipairs({ 'view', 'create', 'edit', 'delete', 'access', 'seal', 'publish' }) do
    mdt.permission('calls.' .. action, 'Calls: ' .. action, 'Dispatch call ' .. action .. ' rights.', {
        category = 'Dispatch', default = { police = (action == 'view' or action == 'edit' or action == 'create') and 0 or 4 },
    })
end
mdt.permission('dispatch.map', 'View live dispatch map', 'See scoped on-duty units and active calls.', { category = 'Dispatch', default = { police = 0 } })

mdt.permission('dispatch.manage', 'Manage dispatch settings', 'Configure department patrol zones and alert producers.', { category = 'Dispatch' })
local function allowed(a, action, id)
    return a and a.onduty and mdt.can(a, 'calls.' .. action, id and { type = 'call', id = id } or nil, { silent = true })
end
local function departments(a, permission)
    if a.superadmin then
        local ids = {}; for id in pairs(mdt.directory.all()) do ids[#ids + 1] = id end; return ids
    end
    return mdt.granting(a, permission)
end
local function owns(a, permission, dept)
    for _, id in ipairs(departments(a, permission)) do if id == dept then return true end end
    return false
end
local function defaults(dept)
    local police = dept and dept.type == 'police'
    return { zones = police and settings.patrolZones or {}, producers = police and settings.exportResources or {}, idleMinutes = 60, alertMinutes = 30 }
end
local function config(dept)
    if configCache[dept] then return configCache[dept] end
    local row = MySQL.single.await('SELECT payload FROM blue_mdt_dispatch_settings WHERE department=?', { dept })
    if row then
        local payload = json.decode(row.payload)
        payload.alertMinutes = payload.alertMinutes or 30
        configCache[dept] = payload
        return payload
    end
    -- Not seeded yet (first boot, or a department made since): the type defaults, uncached, so the seeded or
    -- saved row wins on the next read (polish-1 P2-2).
    return defaults(mdt.directory.get(dept))
end
-- Every guarded (restricted/sealed) call row returned is audited, deduplicated per officer for five minutes.
-- Lists and blip refreshes log 'record.view_background', so the log never claims the officer opened the call.
local function auditView(a, id, action, envelope)
    envelope = envelope or mdt.records.envelope('call', id)
    if not envelope or (envelope.visibility ~= 'restricted' and envelope.visibility ~= 'sealed') then return end
    action = action or 'record.view'
    local key = a.citizenid .. ':' .. id .. ':' .. action
    local now = os.time()
    if not viewAudit[key] or now - viewAudit[key] >= 300 then
        if not viewAudit[key] then -- bounded dedup cache
            local n = 0; for _ in pairs(viewAudit) do n = n + 1 end
            if n > 4096 then viewAudit = {} end
        end
        viewAudit[key] = now
        mdt.audit.log(a, { action = action, record = { type = 'call', id = id } })
    end
end


local function changed(id)
    mdt.broadcast('dispatch.changed', { id = id }, function(a)
        return a.onduty and mdt.can(a, 'calls.view', { type = 'call', id = id }, { silent = true })
    end)
    for _, unit in ipairs(mdt.units.list()) do
        local a = mdt.actor(unit.source)
        if a and a.onduty and mdt.can(a, 'calls.view', { type = 'call', id = id }, { silent = true }) then
            TriggerClientEvent('blue_mdt:dispatch:changed', a.source, { id = id })
        end
    end
end
local function history(a, id, snapshot, summary)
    mdt.revisions.save(a, 'call', id, snapshot, { summary = summary })
    mdt.audit.log(a, { action = 'dispatch.' .. summary, record = { type = 'call', id = id } })
    changed(id)
end
local function fetch(a, id, action, background)
    id = v.id(id)
    if not id then return nil, 'bad_request' end
    if not mdt.can(a, 'calls.' .. (action or 'view'), { type = 'call', id = id }, { silent = true }) then return nil, 'no_permission' end
    local row = MySQL.single.await("SELECT c.*, IF(" .. idleSql .. ", 'stale', c.status) AS status FROM blue_mdt_dispatch_calls c JOIN blue_mdt_records r ON r.record_type='call' AND r.record_id=c.id LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=r.department_id WHERE c.id=?", { id })
    if not row then return nil, 'not_found' end
    if not mdt.can(a, 'calls.' .. (action or 'view'), { type = 'call', id = id }, { silent = true }) then return nil, 'no_permission' end
    if not action then
        auditView(a, id, background and 'record.view_background' or nil)
        local envelope = mdt.records.envelope('call', id)
        row.mine = envelope and envelope.author == a.citizenid or false
        for _, entry in ipairs(MySQL.query.await('SELECT citizenid FROM blue_mdt_dispatch_units WHERE call_id=? AND citizenid=?', { id, a.citizenid }) or {}) do
            if entry.citizenid == a.citizenid then row.mine = true end
        end
    end
    return row
end
-- Serialize read/modify/write and revisions per call without importing private foundation APIs.
local function locked(id, fn)
    local previous = serial[id]
    local gate = promise.new()
    serial[id] = gate
    if previous then Citizen.Await(previous) end
    local ok, result, err = pcall(fn)
    if serial[id] == gate then serial[id] = nil end
    gate:resolve(true)
    if not ok then error(result) end
    return result, err
end
local function create(a, data, origin, trustedCoords, alertId)
    if not allowed(a, 'create') then return nil, 'no_permission' end
    local title, code, priority = v.text(data.title, 120), v.text(data.code, 24), v.int(data.priority, 1, 3)
    local coords = trustedCoords
    if not title or not code or not priority or not coords then return nil, 'bad_request' end
    local department = v.int(data.department, 1) or a.primary
    if not department then return nil, 'bad_request' end
    -- The checked create enforces authority in this exact owning department.
    local id = MySQL.scalar.await('SELECT UUID()')
    if not id or not allowed(a, 'create') then return nil, 'no_permission' end
    local statements = {
        { query = 'INSERT INTO blue_mdt_dispatch_calls (id,title,code,priority,x,y,z,origin) VALUES (?,?,?,?,?,?,?,?)',
          values = { id, title, code, priority, coords.x, coords.y, coords.z, origin } },
    }
    if alertId then statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_dispatch_alerts WHERE id=?', values = { alertId } } end
    local ok, err = mdt.records.create(a, 'call', id, statements, { department = department, visibility = 'internal' })
    if not ok then return nil, err end
    history(a, id, { title = title, code = code, priority = priority, status = 'open' }, 'created')
    return { id = id }
end

mdt.record('call', {
    label = 'Dispatch call', permission = 'calls', prefix = '#', icon = 'radio', colour = '#e8b35a',
    route = { page = 'dispatch', param = 'id' },
    info = function(ids)
        local out = {}
        for _, row in ipairs(MySQL.query.await('SELECT id,title,code FROM blue_mdt_dispatch_calls WHERE id IN (?)', { ids }) or {}) do
            out[row.id] = { title = row.title, subtitle = row.code }
        end
        return out
    end,
    search = function(_, query, limit)
        return MySQL.query.await('SELECT id,title,code AS subtitle FROM blue_mdt_dispatch_calls WHERE title LIKE ? ORDER BY created_at DESC LIMIT ?', { v.like(query), math.min(limit, 25) }) or {}
    end,
})

mdt.callback('dispatch.session', { read = true, custom = true, reason = 'Returns only the caller dispatch permissions without opening the MDT.' }, function(a)
    return { view = allowed(a, 'view') == true }
end)
mdt.callback('dispatch.manageDepartments', { perm = 'dispatch.manage', read = true }, function(a)
    return departments(a, 'dispatch.manage')
end)

mdt.callback('dispatch.list', { perm = 'calls.view', read = true }, function(a, data)
    if not a.onduty then return nil, 'no_permission' end
    local page = v.page(data, 25)
    local where, args = mdt.sqlFilter(a, 'calls.view', 'call', 'r')
    local base = [[ FROM blue_mdt_dispatch_calls c JOIN blue_mdt_records r ON r.record_type = 'call' AND r.record_id = c.id LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=r.department_id WHERE ]] .. where
    if data.history == true then
        base = base .. " AND (c.status = 'closed' OR " .. idleSql .. ')'
    else
        base = base .. " AND c.status <> 'closed' AND NOT " .. idleSql
    end
    local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, args) or 0
    args[#args + 1], args[#args + 2] = page.perPage, page.offset
    table.insert(args, 1, a.citizenid)
    local rows = MySQL.query.await("SELECT c.*, EXISTS (SELECT 1 FROM blue_mdt_dispatch_units mine WHERE mine.call_id=c.id AND mine.citizenid=?) AS attached, IF(" .. idleSql .. ", 'stale', c.status) AS status" .. base .. (data.history == true and ' ORDER BY c.created_at DESC LIMIT ? OFFSET ?' or ' ORDER BY c.priority, c.created_at DESC LIMIT ? OFFSET ?'), args) or {}
    local ids = {}; for _, row in ipairs(rows) do ids[#ids + 1] = row.id end
    local envelopes = mdt.records.envelopes('call', ids)
    local filtered = {}
    for _, row in ipairs(rows) do
        if mdt.can(a, 'calls.view', { type = 'call', id = row.id }, { silent = true }) then
            local envelope = envelopes[row.id]
            row.mine = envelope and envelope.author == a.citizenid or row.attached == 1
            filtered[#filtered + 1] = row
            auditView(a, row.id, 'record.view_background', envelope)
        end
    end
    rows = filtered
    if not mdt.can(a, 'calls.view') then return nil, 'no_permission' end
    return v.pageResult(rows, total, page)
end)
mdt.callback('dispatch.blip', { perm = 'calls.view', read = true }, function(a, data)
    return fetch(a, data.id, nil, true)
end)
mdt.callback('dispatch.get', { perm = 'calls.view', read = true }, function(a, data)
    local row, err = fetch(a, data.id)
    if not row then return nil, err end
    local assigned = MySQL.query.await('SELECT citizenid, attached_at FROM blue_mdt_dispatch_units WHERE call_id = ? LIMIT 64', { row.id }) or {}
    row.units = {}
    local visible = mdt.units.visible(a)
    for _, entry in ipairs(assigned) do
        for _, unit in ipairs(visible) do
            if unit.citizenid == entry.citizenid then row.units[#row.units + 1] = unit end
        end
    end
    if not mdt.can(a, 'calls.view', { type = 'call', id = row.id }, { silent = true }) then return nil, 'no_permission' end
    row.canEdit = allowed(a, 'edit', row.id)
    row.canDelete = allowed(a, 'delete', row.id)
    return row
end)
mdt.callback('dispatch.create', { perm = 'calls.create' }, function(a, data)
    -- Manual call locations are always resolved from the sender's server ped.
    local ped = GetPlayerPed(a.source)
    if ped == 0 then return nil, 'bad_request' end
    return create(a, data, 'manual', policy.coords(GetEntityCoords(ped)))
end)
mdt.callback('dispatch.edit', { perm = 'calls.edit' }, function(a, data)
    local id = v.id(data.id)
    local status, priority = v.enum(data.status, statuses), v.int(data.priority, 1, 3)
    if not id or not status or not priority then return nil, 'bad_request' end
    return locked(id, function()
        local row, err = fetch(a, id, 'edit')
        if not row then return nil, err end
        if not allowed(a, 'edit', id) then return nil, 'no_permission' end
        local ok
        ok, err = mdt.records.update(a, 'call', id, {
            { query = 'UPDATE blue_mdt_dispatch_calls SET status=?, priority=?, updated_at=NOW() WHERE id=?', values = { status, priority, id } },
        })
        if not ok then return nil, err end
        history(a, id, { status = status, priority = priority }, 'edited')
        return true
    end)
end)
mdt.callback('dispatch.attach', { perm = 'calls.edit' }, function(a, data)
    local id = v.id(data.id)
    local cid = data.citizenid == nil and a.citizenid or v.citizenid(data.citizenid)
    if not id or not cid or type(data.detach) ~= 'boolean' then return nil, 'bad_request' end
    return locked(id, function()
        local row, err = fetch(a, id, 'edit')
        if not row then return nil, err end
        if row.status == 'closed' then return nil, 'bad_request' end
        local found = false
        for _, unit in ipairs(mdt.units.visible(a)) do
            if unit.citizenid == cid then found = true end
        end
        -- Off-duty units may be removed without exposing their profile.
        if not found and not data.detach then return nil, 'no_permission' end
        local count = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_dispatch_units WHERE call_id=?', { id }) or 0
        if count >= 64 and not data.detach then return nil, 'too_large' end
        if not allowed(a, 'edit', id) then return nil, 'no_permission' end
        local statement = data.detach and 'DELETE FROM blue_mdt_dispatch_units WHERE call_id=? AND citizenid=?'
            or 'INSERT IGNORE INTO blue_mdt_dispatch_units (call_id,citizenid) VALUES (?,?)'
        local nextStatus = not data.detach and (row.status == 'open' or row.status == 'stale') and 'responding' or row.status
        local ok
        ok, err = mdt.records.update(a, 'call', id, {
            { query = statement, values = { id, cid } },
            { query = 'UPDATE blue_mdt_dispatch_calls SET status=?, updated_at=NOW() WHERE id=?', values = { nextStatus, id } },
        })
        if not ok then return nil, err end
        history(a, id, { citizenid = cid, detached = data.detach, status = nextStatus }, 'unit_changed')
        return true
    end)
end)
mdt.callback('dispatch.delete', { perm = 'calls.delete' }, function(a, data)
    local id = v.id(data.id)
    if not id then return nil, 'bad_request' end
    return locked(id, function()
        if not allowed(a, 'delete', id) then return nil, 'no_permission' end
        local row, err = fetch(a, id, 'delete')
        if not row then return nil, err end
        -- Captured actors, not sources: a character replaced while the delete awaits learns nothing (mgmt-5 R5-1).
        local recipients = {}
        for _, unit in ipairs(mdt.units.list()) do
            local viewer = mdt.actor(unit.source)
            if viewer and viewer.onduty and mdt.can(viewer, 'calls.view', { type = 'call', id = id }, { silent = true }) then recipients[#recipients + 1] = viewer end
        end
        local ok
        ok, err = mdt.records.delete(a, 'call', id, {
            { query = 'DELETE FROM blue_mdt_dispatch_units WHERE call_id=?', values = { id } },
            { query = 'DELETE FROM blue_mdt_dispatch_calls WHERE id=?', values = { id } },
        })
        if not ok then return nil, err end
        -- Invalidate lists after deletion without disclosing a now-unresolvable record id.
        mdt.audit.log(a, { action = 'dispatch.deleted', record = { type = 'call', id = id } })
        mdt.pushActors(recipients, 'dispatch.changed', { id = id, deleted = true })
        for _, viewer in ipairs(recipients) do
            if mdt.current(viewer) then TriggerClientEvent('blue_mdt:dispatch:changed', viewer.source, { id = id, deleted = true }) end
        end
        return true
    end)
end)

mdt.callback('dispatch.map', { perm = 'dispatch.map', read = true }, function(a)
    if not a.onduty then return nil, 'no_permission' end
    local visible = mdt.units.visible(a)
    local units = {}
    for _, unit in ipairs(visible) do
        local actor = mdt.actor(unit.source)
        local ped = actor and actor.onduty and GetPlayerPed(unit.source) or 0
        if ped ~= 0 then
            units[#units + 1] = { citizenid = unit.citizenid, callsign = unit.callsign, name = unit.name, status = unit.status, coords = policy.coords(GetEntityCoords(ped)) }
        end
    end
    if not mdt.can(a, 'dispatch.map') or not a.onduty then return nil, 'no_permission' end
    -- Units.visible rechecks officer envelopes; native coordinates are read after its awaits.
    local zones = {}
    for _, dept in ipairs(departments(a, 'calls.view')) do
        for _, zone in ipairs(config(dept).zones) do zones[#zones + 1] = zone end
    end
    return { units = units, zones = zones }
end)
mdt.callback('dispatch.zones', { perm = 'calls.view', read = true }, function(a)
    if not a.onduty then return nil, 'no_permission' end
    local zones = {}
    for _, dept in ipairs(departments(a, 'calls.view')) do
        local prefs = config(dept)
        if owns(a, 'calls.view', dept) then
            for _, zone in ipairs(prefs.zones) do zones[#zones + 1] = zone end
        end
    end
    return { zones = zones }
end)
mdt.callback('dispatch.waypoint', { perm = 'calls.view', read = true }, function(a, data)
    local row, err = fetch(a, data.id)
    if not row then return nil, err end
    if not mdt.current(a) then return nil, 'session_changed' end -- fetch awaits: never send to a replaced caller (R6-1)
    TriggerClientEvent('blue_mdt:dispatch:waypoint', a.source, { x = row.x, y = row.y })
    return true
end)

mdt.stats.define('calls.active', { label = 'Active calls', order = 50, tone = 'amber' })
mdt.stats.provide('calls.active', function(a)
    local where, args = mdt.sqlFilter(a, 'calls.view', 'call', 'r')
    return { value = MySQL.scalar.await([[SELECT COUNT(*) FROM blue_mdt_dispatch_calls c JOIN blue_mdt_records r
        ON r.record_type='call' AND r.record_id=c.id LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=r.department_id WHERE c.status <> 'closed' AND NOT ]] .. idleSql .. ' AND ' .. where, args) or 0 }
end, 'calls.view')


-- Settings belong to a department, including its trusted producer list. Defaults seed once.
CreateThread(function()
    while not mdt.ready do Wait(1000) end
    for id, dept in pairs(mdt.directory.all()) do
        MySQL.insert.await('INSERT IGNORE INTO blue_mdt_dispatch_settings (department,payload) VALUES (?,?)', { id, json.encode(defaults(dept)) })
        configCache[id] = nil
    end
end)
mdt.callback('dispatch.settings', { perm = 'dispatch.manage', read = true }, function(a, data)
    local dept = v.int(data.department, 1) or a.primary
    if not dept or not owns(a, 'dispatch.manage', dept) then return nil, 'no_permission' end
    local result = config(dept)
    if not owns(a, 'dispatch.manage', dept) then return nil, 'no_permission' end
    result.department = dept
    return result
end)
mdt.callback('dispatch.settingsSave', { perm = 'dispatch.manage' }, function(a, data)
    local dept, idle = v.int(data.department, 1), v.int(data.idleMinutes, 5, 1440)
    if not dept or not owns(a, 'dispatch.manage', dept) then return nil, 'no_permission' end
    local alertMinutes = v.int(data.alertMinutes or 30, 1, 1440)
    if not alertMinutes or not idle or type(data.zones) ~= 'table' or #data.zones > 32 or type(data.producers) ~= 'table' then return nil, 'bad_request' end
    local zones, producers, n = {}, {}, 0
    for _, zone in ipairs(data.zones) do
        if type(zone) ~= 'table' then return nil, 'bad_request' end
        local name, coords, radius = v.text(zone.name, 64), policy.coords(zone.coords), v.int(zone.radius, 10, 5000)
        if not name or not coords or not radius then return nil, 'bad_request' end
        zones[#zones + 1] = { name = name, coords = coords, radius = radius }
    end
    for resource, enabled in pairs(data.producers) do
        n = n + 1
        if n > 32 or type(resource) ~= 'string' or #resource > 64 or not resource:match('^[%w_-]+$') or enabled ~= true then return nil, 'bad_request' end
        producers[resource] = true
    end
    local payload = { zones = zones, producers = producers, idleMinutes = idle, alertMinutes = alertMinutes }
    if not owns(a, 'dispatch.manage', dept) then return nil, 'no_permission' end
    MySQL.update.await('INSERT INTO blue_mdt_dispatch_settings (department,payload) VALUES (?,?) ON DUPLICATE KEY UPDATE payload=VALUES(payload)', { dept, json.encode(payload) })
    configCache[dept] = payload
    mdt.audit.log(a, { action = 'dispatch.settings_changed', details = { department = dept, snapshot = payload } })
    mdt.broadcast('dispatch.settingsChanged', {}, function(viewer) return owns(viewer, 'calls.view', dept) end)
    return true
end)
local function alertPush(dept, alert)
    mdt.broadcast('dispatch.alertsChanged', {}, function(a) return a.onduty and owns(a, 'calls.view', dept) end)
    if alert then
        for _, unit in ipairs(mdt.units.list()) do
            local a = mdt.actor(unit.source)
            if a and a.onduty and owns(a, 'calls.view', dept) then TriggerClientEvent('blue_mdt:dispatch:alert', a.source, alert) end
        end
    end
end
local function forgetAlert(id)
    for key, item in pairs(dedupe) do if item.id == id then dedupe[key] = nil end end
end
local function charge(origin)
    local now = os.time()
    local bucket = limits[origin] or { tokens = 10, time = now }
    bucket.tokens = math.min(10, bucket.tokens + now - bucket.time); bucket.time = now
    limits[origin] = bucket
    if bucket.tokens < 1 then return false end
    bucket.tokens = bucket.tokens - 1
    return true
end
local function expired(row)
    return tonumber(row.expired) == 1
end
local alertSelect = "SELECT a.*, (a.created_at <= TIMESTAMPADD(MINUTE, -COALESCE(JSON_VALUE(ds.payload,'$.alertMinutes'),30), NOW())) AS expired FROM blue_mdt_dispatch_alerts a LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=a.department"
local function removeAlert(row, actor, reason)
    local affected = MySQL.update.await('DELETE FROM blue_mdt_dispatch_alerts WHERE id=?', { row.id })
    if affected ~= 1 then return nil, 'not_found' end
    forgetAlert(row.id)
    mdt.audit.log(actor, { action = reason and 'dispatch.alert_dismissed' or 'dispatch.alert_expired', details = { source = row.origin, alert = row.id, department = row.department, reason = reason } })
    alertPush(row.department, { id = row.id, deleted = true })
    return true
end
CreateThread(function()
    while not mdt.ready do Wait(1000) end
    while true do
        -- One DB error must not end expiry for good (stale alert blips would stay on every map).
        local ok, err = pcall(function()
            local rows = MySQL.query.await([[SELECT a.* FROM blue_mdt_dispatch_alerts a LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=a.department WHERE a.created_at <= TIMESTAMPADD(MINUTE, -COALESCE(JSON_VALUE(ds.payload,'$.alertMinutes'),30), NOW()) LIMIT 200]]) or {}
            for _, row in ipairs(rows) do
                locked('alert:' .. row.id:lower(), function() removeAlert(row) end)
            end
        end)
        if not ok then lib.print.error(('dispatch alert expiry failed: %s'):format(err)) end
        Wait(60000)
    end
end)
local function pending(data, origin, key, batch)
    if type(data) ~= 'table' then return nil, 'bad_request' end
    local ok, encoded = pcall(json.encode, data)
    if not ok or #encoded > 2048 then return nil, 'too_large' end
    local title, code, priority = v.text(data.title, 120), v.text(data.code, 24), v.int(data.priority, 1, 3)
    local coords, dept = policy.coords(data.coords), v.int(data.department, 1)
    if not title or not code or not priority or not coords or not dept or not mdt.directory.get(dept) then return nil, 'bad_request' end
    local now = os.time()
    -- Bounded expiration cache; malformed input never charges the producer bucket.
    for k, item in pairs(dedupe) do if item.expires <= now then dedupe[k] = nil end end
    key = origin .. ':' .. dept .. ':' .. (key or (code .. ':' .. math.floor(coords.x / 10) .. ':' .. math.floor(coords.y / 10)))
    if dedupe[key] then return { id = dedupe[key].id, duplicate = true } end
    if not (batch and batch.charged) then
        if not charge(origin) then return nil, 'rate_limited' end
        if batch then batch.charged = true end
    end
    local id = MySQL.scalar.await('SELECT UUID()')
    MySQL.insert.await('INSERT INTO blue_mdt_dispatch_alerts (id,department,title,code,priority,x,y,z,origin) VALUES (?,?,?,?,?,?,?,?,?)', { id, dept, title, code, priority, coords.x, coords.y, coords.z, origin })
    dedupe[key] = { id = id, expires = now + (origin == 'blue_vin' and 180 or 30) }
    mdt.audit.log(nil, { action = 'dispatch.alert_received', details = { source = origin, alert = id, department = dept } })
    alertPush(dept, { id = id, title = title, code = code, priority = priority, x = coords.x, y = coords.y, z = coords.z, pending = true })
    return { id = id }
end
-- Dispatch moved to blue_dispatch (owner decision 2026-11-17). While it runs, alerts go there and this module
-- takes none, so nothing alerts twice. Producers call exports.blue_dispatch:Alert instead.
local function moved() return GetResourceState('blue_dispatch') == 'started' end
exports('Alert', function(data)
    if moved() then return nil, 'moved_to_blue_dispatch' end
    local caller = GetInvokingResource()
    if not caller or GetResourceState(caller) ~= 'started' then return nil, 'no_permission' end
    if type(data) ~= 'table' then return nil, 'bad_request' end
    if data.department ~= nil then
        local dept = v.int(data.department, 1)
        if not dept or not config(dept).producers[caller] then return nil, 'no_permission' end
        return pending(data, 'export:' .. caller)
    end
    -- Optional department fans out only to police departments trusting this producer.
    local ids, failures, batch = {}, {}, {}
    for dept, info in pairs(mdt.directory.all()) do
        if info.type == 'police' and config(dept).producers[caller] then
            local copy = {}; for key, value in pairs(data) do copy[key] = value end
            copy.department = dept
            local result, err = pending(copy, 'export:' .. caller, nil, batch)
            if result then ids[#ids + 1] = result.id else failures[#failures + 1] = { department = dept, error = err } end
        end
    end
    if #ids == 0 then return nil, failures[1] and failures[1].error or 'no_receiver' end
    return { id = ids[1], ids = ids, errors = failures }
end)
mdt.callback('dispatch.alerts', { perm = 'calls.view', read = true }, function(a, data)
    if not a.onduty then return nil, 'no_permission' end
    local ids, page = departments(a, 'calls.view'), v.page(data, 25)
    if #ids == 0 then return v.pageResult({}, 0, page) end
    local total = MySQL.scalar.await([[SELECT COUNT(*) FROM blue_mdt_dispatch_alerts a LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=a.department WHERE a.department IN (?) AND a.created_at > TIMESTAMPADD(MINUTE, -COALESCE(JSON_VALUE(ds.payload,'$.alertMinutes'),30), NOW())]], { ids }) or 0
    local rows = MySQL.query.await([[SELECT a.* FROM blue_mdt_dispatch_alerts a LEFT JOIN blue_mdt_dispatch_settings ds ON ds.department=a.department WHERE a.department IN (?) AND a.created_at > TIMESTAMPADD(MINUTE, -COALESCE(JSON_VALUE(ds.payload,'$.alertMinutes'),30), NOW()) ORDER BY a.created_at DESC LIMIT ? OFFSET ?]], { ids, page.perPage, page.offset }) or {}
    local out = {}
    for _, row in ipairs(rows) do if owns(a, 'calls.view', row.department) then out[#out + 1] = row end end
    return v.pageResult(out, total, page)
end)
mdt.callback('dispatch.accept', { perm = 'calls.create' }, function(a, data)
    local id = v.id(data.id)
    if not id or not a.onduty then return nil, 'bad_request' end
    id = id:lower()
    return locked('alert:' .. id, function()
        local row = MySQL.single.await(alertSelect .. ' WHERE a.id=?', { id })
        if not row then return nil, 'not_found' end
        if expired(row) then removeAlert(row); return nil, 'not_found' end
        if not owns(a, 'calls.view', row.department) or not owns(a, 'calls.create', row.department) then return nil, 'no_permission' end
        local result, err = create(a, row, row.origin, { x = row.x, y = row.y, z = row.z }, id)
        if result then
            forgetAlert(id)
            mdt.audit.log(a, { action = 'dispatch.alert_accepted', details = { source = row.origin, alert = id, call = result.id, acceptedBy = a.citizenid } })
            alertPush(row.department, { id = id, deleted = true })
        end
        return result, err
    end)
end)
mdt.callback('dispatch.dismiss', { perm = 'calls.edit' }, function(a, data)
    local id, reason = v.id(data.id), v.text(data.reason, 500)
    if not id or not reason then return nil, 'bad_request' end
    id = id:lower()
    return locked('alert:' .. id, function()
        local row = MySQL.single.await(alertSelect .. ' WHERE a.id=?', { id })
        if not row then return nil, 'not_found' end
        if not a.onduty or not owns(a, 'calls.edit', row.department) then return nil, 'no_permission' end
        if expired(row) then removeAlert(row); return nil, 'not_found' end
        return removeAlert(row, a, reason)
    end)
end)
mdt.callback('dispatch.alertWaypoint', { perm = 'calls.view', read = true }, function(a, data)
    local id = v.id(data.id)
    if not id then return nil, 'bad_request' end
    local row = MySQL.single.await(alertSelect .. ' WHERE a.id=?', { id:lower() })
    if not row or expired(row) then return nil, 'not_found' end
    if not a.onduty or not owns(a, 'calls.view', row.department) then return nil, 'no_permission' end
    if not mdt.current(a) then return nil, 'session_changed' end -- the alert read awaits (R6-1)
    TriggerClientEvent('blue_mdt:dispatch:waypoint', a.source, { x = row.x, y = row.y })
    return true
end)
local function produce(origin, title, code, coords, key, priority)
    local batch = {}
    for dept, info in pairs(mdt.directory.all()) do
        if info.type == 'police' and config(dept).producers[origin] then
            pending({ title = title, code = code, priority = priority or 2, coords = coords, department = dept }, origin, key, batch)
        end
    end
end
-- Local event only: never register this hook as a network event.
AddEventHandler('blue_vin:stolenHit', function(_, vin, entity, record)
    if moved() or GetResourceState('blue_vin') ~= 'started' or type(vin) ~= 'string' or type(record) ~= 'table' then return end
    local ok, coords = pcall(function() return policy.coords(GetEntityCoords(entity)) end)
    if ok and coords then produce('blue_vin', 'Stolen vehicle inspected: ' .. vin:sub(1, 32), 'STOLEN', coords, vin) end
end)
for _, event in ipairs({ 'police:server:policeAlert', 'police:server:FlaggedPlateTriggered' }) do
    RegisterNetEvent(event)
    AddEventHandler(event, function(_, _, playerSource)
        if moved() or GetResourceState('qbx_police') ~= 'started' then return end
        local src = tonumber(source)
        if not src or src == 0 then
            if GetInvokingResource() ~= 'qbx_police' then return end
            src = tonumber(playerSource)
        end
        if not src or GetPlayerPed(src) == 0 then return end
        local a = mdt.actor(src)
        if not a or not a.onduty then return end
        local police = false
        for _, dept in ipairs(a.departments or {}) do
            local info = mdt.directory.get(dept)
            if info and info.type == 'police' then police = true end
        end
        if not police then return end
        local now = os.time()
        local bucket = playerLimits[src] or { tokens = 3, time = now }
        bucket.tokens = math.min(3, bucket.tokens + (now - bucket.time) / 20); bucket.time = now
        playerLimits[src] = bucket
        if bucket.tokens < 1 then return end
        local ok, coords = pcall(function() return policy.coords(GetEntityCoords(GetPlayerPed(src))) end)
        if ok and coords then
            bucket.tokens = bucket.tokens - 1
            produce('qbx_police', event:find('Flagged', 1, true) and 'Officer flagged-plate alert' or 'Officer emergency alert', 'POLICE', coords, nil, event:find('Flagged', 1, true) and 2 or 1)
        end
    end)
end
AddEventHandler('playerDropped', function() playerLimits[tonumber(source)] = nil end)
