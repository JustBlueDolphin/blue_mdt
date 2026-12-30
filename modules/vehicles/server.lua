local mdt = require 'server.mdt'
local policy = require 'modules.vehicles.policy'
local stock = require 'modules.vehicles.stock'
local v = mdt.validate
local system = mdt.system()
local kinds = { vehicle = true, bolo = true, impound = true, weapon = true }
local reasons = {
    obstruction = { label = 'Obstruction', fee = 250, hours = 0 },
    seizure = { label = 'Investigative seizure', fee = 500, hours = 24 },
    unsafe = { label = 'Unsafe vehicle', fee = 350, hours = 0 },
}
local busy = {}
local reconcile
local labels = { vehicle = 'Vehicle', bolo = 'BOLO', impound = 'Impound', weapon = 'Weapon' }
local icons = { vehicle = 'car', bolo = 'alert', impound = 'lock', weapon = 'shield' }
local function external(resource, name, ...)
    if GetResourceState(resource) ~= 'started' then return nil, 'integration_unavailable' end
    local args = table.pack(...)
    local ok, result, err = pcall(function() return exports[resource][name](nil, table.unpack(args, 1, args.n)) end)
    if not ok then return nil, 'integration_failed' end
    return result, err
end
for kind in pairs(kinds) do
    for _, action in ipairs({ 'view', 'create', 'edit', 'delete', 'access', 'seal', 'publish' }) do
        mdt.permission(kind .. '.' .. action, action .. ' ' .. kind .. ' records', 'Vehicles module: ' .. action .. ' ' .. kind .. ' records.', {
            category = 'Vehicles and weapons', default = (kind == 'impound' and action == 'create') and { police = 2 } or (action == 'view' or action == 'create') and (action == 'create' and (kind == 'vehicle' or kind == 'weapon') and { police = 0 } or { police = 0, doj = 0 })
                or action == 'edit' and { police = 2 } or nil,
        })
    end
end
for _, action in ipairs({ 'stolen', 'recovered' }) do
    mdt.permission('vehicle.' .. action, action == 'stolen' and 'Report stolen' or 'Mark recovered', 'Change the VIN registry stolen flag.', {
        category = 'Vehicles and weapons', default = { police = 1 },
    })
end
mdt.permission('impound.release', 'Release impounds', 'Authorise an administrative garage release; quoted fees are waived.', { category = 'Vehicles and weapons' })

mdt.permission('impound.hold', 'Police holds', 'Put or lift a police hold on an impounded vehicle: the owner cannot collect it while held.', { category = 'Vehicles and weapons', default = { police = 2 } })
mdt.permission('vehicle.security', 'See vehicle security', 'Alarm, immobiliser, GPS tracker and jammer on the vehicle page.', { category = 'Vehicles and weapons', default = { police = 0 } })
mdt.permission('vehicle.finance', 'See vehicle loans', 'Dealership loan status on the vehicle page. Each view is audited.', { category = 'Vehicles and weapons' })
mdt.permission('weapons.locate', 'Locate weapon holders', 'Live serial lookup; every attempt requires an audited reason.', { category = 'Vehicles and weapons' })
mdt.permission('vehicles.manage', 'Reconcile impounds', 'Resolve uncertain garage operations with a recorded reason.', { category = 'Vehicles and weapons' })

local function ref(kind, id) return { type = kind, id = id } end

local function openBolos(a, subject)
    if not mdt.can(a, 'bolo.view', nil, { silent = true }) then return {} end
    local where, params = mdt.sqlFilter(a, 'bolo.view', 'bolo', 'r')
    table.insert(params, 1, subject)
    return mdt.filter(a, 'bolo.view', 'bolo', MySQL.query.await([[SELECT x.id, x.title FROM blue_mdt_vehicles_entries x
        JOIN blue_mdt_records r ON r.record_type='bolo' AND r.record_id=x.id
        WHERE x.kind='bolo' AND x.status='open' AND x.subject=? AND ]] .. where .. ' ORDER BY x.created_at DESC LIMIT 10', params) or {})
end

local function stockLookup(a, plate, expected, includeBolos)
    if not mdt.can(a, 'vehicle.view') or not mdt.can(a, 'vehicle.create', nil, { silent = true }) then return nil, 'no_permission' end
    if not stock.available() then return nil, 'integration_unavailable' end
    local id, err = external('qbx_vehicles', 'GetVehicleIdByPlate', plate)
    if id == nil and not err then
        -- The Qbox plate export can miss leading spaces in legacy rows.
        local ok, candidate = pcall(MySQL.scalar.await, stock.byPlate, { plate })
        if not ok then return nil, 'integration_failed' end
        if not candidate then return nil, 'not_found' end
        id = candidate
    end
    id = v.int(id, 1)
    if not id then return nil, 'integration_failed' end
    local subject = 'q:' .. id
    if expected and subject ~= expected then return nil, 'stale' end
    local car = external('qbx_vehicles', 'GetPlayerVehicle', id)
    if type(car) ~= 'table' or v.int(car.id, 1) ~= id then return nil, 'integration_failed' end
    local registered = type(car.props) == 'table' and car.props.plate or car.plate
    local model, owner = v.text(car.modelName, 64), car.citizenid
    if policy.plate(registered) ~= plate or not model or (owner ~= nil and not v.citizenid(owner)) then
        return nil, 'integration_unavailable'
    end
    -- The server rechecks the registration under the record lock on BOLO writes.
    local bolos = includeBolos and openBolos(a, subject) or nil
    local ok, exact = pcall(MySQL.scalar.await, [[SELECT ]] .. stock.unique .. [[ FROM player_vehicles pv
        WHERE pv.id=? AND COALESCE(pv.citizenid, '')=? AND pv.vehicle=? AND UPPER(TRIM(pv.plate))=?]], { id, owner or '', model, plate })
    if not ok or exact == nil then return nil, 'integration_unavailable' end
    if exact ~= 1 and exact ~= true then return nil, 'ambiguous_plate' end
    if owner and (not mdt.loaded('people') or not mdt.can(a, 'people.view', ref('person', owner))) then return nil, 'restricted' end
    if not mdt.current(a) or not mdt.can(a, 'vehicle.view') or not mdt.can(a, 'vehicle.create', nil, { silent = true }) then
        return nil, 'no_permission'
    end
    if not stock.running() then return nil, 'integration_unavailable' end
    return { stock = true, id = subject, plate = plate, model = model, owner = owner, bolos = bolos }
end

local function vinByPlate(plate)
    local vin, err = external('blue_vin', 'GetVinByPlate', plate)
    if not vin then return nil, err or 'not_found' end
    if type(vin) ~= 'string' or #vin ~= 17 or not vin:match('^%w+$') then return nil, 'integration_failed' end
    return vin
end

local function row(id)
    local item = MySQL.single.await('SELECT * FROM blue_mdt_vehicles_entries WHERE id = ?', { id })
    if item then item.data = v.json(item.payload, {}); item.payload = nil end
    return item
end
local function get(a, kind, id, action)
    id = v.id(id)
    if not id or not kinds[kind] then return nil, 'bad_request' end
    if not mdt.can(a, kind .. '.' .. (action or 'view'), ref(kind, id)) then return nil, 'no_permission' end
    local item = row(id)
    if not item or item.kind ~= kind then return nil, 'not_found' end
    if not mdt.can(a, kind .. '.' .. (action or 'view'), ref(kind, id)) then return nil, 'no_permission' end
    return item
end
---blue_vin records for many VINs in one export call, keyed by VIN. Uses GetRecords when blue_vin has it,
---else one GetRecord per VIN. A VIN missing from the result has no readable record.
---@param vins string[]
---@return table<string, table>
local function vinRecords(vins)
    local out = {}
    if #vins == 0 then return out end
    local batch = external('blue_vin', 'GetRecords', vins)
    if type(batch) == 'table' then
        -- keyed by VIN, or a list of records that carry their own vin
        for key, record in pairs(batch) do
            if type(record) == 'table' then
                local vin = type(key) == 'string' and key or record.vin
                if vin then out[vin] = record end
            end
        end
        return out
    end
    for _, vin in ipairs(vins) do
        local record = external('blue_vin', 'GetRecord', vin)
        if type(record) == 'table' then out[vin] = record end
    end
    return out
end
-- A VIN is shown only while blue_vin can read it and it is not scratched (fails closed).
local function readableVin(record)
    return type(record) == 'table' and not record.scratched and record.status ~= 'scratched'
end
---@param known table<string, table>? records already fetched with vinRecords
local function liveVin(vin, known)
    if known then return known[vin] end
    return external('blue_vin', 'GetRecord', vin)
end
local function vinHidden(vin, known)
    return not readableVin(liveVin(vin, known))
end
-- BOLOs keep a stable vehicle reference. Resolve an exact plate only if both
-- the registration and its current plate are visible. Other searches must
-- still work when the optional registry is unavailable.
local function boloByPlate(a, plate)
    if stock.running() then
        local registration = stockLookup(a, plate)
        return registration and registration.id
    end
    if GetResourceState('blue_vin') ~= 'started' or not mdt.can(a, 'vehicle.view', nil, { silent = true }) then return end
    local vin = vinByPlate(plate)
    if not vin then return end
    local id = 'v:' .. vin
    if not mdt.can(a, 'vehicle.view', ref('vehicle', id), { silent = true }) then return end
    local record = external('blue_vin', 'GetRecord', vin)
    if readableVin(record) and record.vin == vin and policy.plate(record.plate) == plate then return id end
end
-- The MDT title is a snapshot from the first lookup. Plates can change while the VIN stays the same.
local function registrationTitle(record, vin)
    return type(record.plate) == 'string' and record.plate .. ' / ' .. vin or vin
end
-- blue_vin includes theft status in batched registrations. Providers with
-- smaller records can supply IsStolen. Pending journal entries take precedence.
local function registrationStatus(previous, record, vin, stolen)
    if previous == 'stolen_pending' or previous == 'recovered_pending' then return previous end
    if type(stolen) ~= 'boolean' then
        if record.status == 'stolen' or record.stolen_at then stolen = true
        elseif record.status == 'clean' then stolen = false
        else stolen = external('blue_vin', 'IsStolen', vin) end
    end
    if type(stolen) ~= 'boolean' then return previous end
    if stolen then return 'stolen' end
    if previous == 'stolen' or previous == 'recovered' then return 'recovered' end
    return 'registered'
end
-- A stock subject has no VIN. Show only its current, unambiguous registration.
local function boloVin(item) return type(item.subject) == 'string' and item.subject:match('^v:(.+)$') or nil end
local function redactBolo(a, item, known, registrations)
    local id = stock.id(item.subject)
    if id then
        local car = (registrations or stock.read(a, { id }))[item.subject]
        if car then item.registration = car; return false end
        item.subjectHidden, item.subject = 'unavailable', 'Registration unavailable'
        return true
    end
    local vin = boloVin(item)
    if not vin then return false end
    local live = liveVin(vin, known)
    if readableVin(live) then return false end
    local scratched = type(live) == 'table' and (live.scratched or live.status == 'scratched')
    item.subjectHidden = scratched and 'scratched' or 'unavailable'
    item.subject = scratched and 'Scratched VIN' or 'Registration unavailable'
    return true
end
local function revision(a, item, summary)
    mdt.revisions.save(a, item.kind, item.id, item, { summary = summary })
    mdt.audit.log(a, { action = 'vehicles.' .. summary, record = ref(item.kind, item.id), details = { status = item.status } })
    mdt.broadcastRecord(item.kind, item.id, 'vehicles.changed', { type = item.kind, id = item.id })
end
-- Announcements (modules/announce): a BOLO opening or closing. The VIN goes along only for a vehicle BOLO whose
-- registry record is readable and not scratched; the announce module decides per department and per visibility.
local announce = require 'modules.announce.emit'
local function announceBolo(id, subject, opened)
    local vin = type(subject) == 'string' and subject:match('^v:(.+)$')
    -- Resolved by announce at delivery, after its own awaits: a VIN scratched meanwhile never goes out.
    announce.emit(opened and 'bolo.created' or 'bolo.closed', { type = 'bolo', id = id }, { vin = vin and function()
        local record = external('blue_vin', 'GetRecord', vin)
        return readableVin(record) and vin or nil
    end or nil })
end

local function save(a, item, creating, extra, check)
    local target, before
    if not creating then target = ref(item.kind, item.id); local current = row(item.id); before = current and current.status end
    -- Creation has no envelope yet; checked create builds and authorises its owning department.
    if not mdt.can(a, item.kind .. (creating and '.create' or '.edit'), target) then return nil, 'no_permission' end
    local statements = { { query = creating and [[INSERT INTO blue_mdt_vehicles_entries (id,kind,title,subject,status,payload) VALUES (?,?,?,?,?,?)]]
        or [[UPDATE blue_mdt_vehicles_entries SET kind=?,title=?,subject=?,status=?,payload=?,updated_at=NOW() WHERE id=?]],
        values = creating and { item.id, item.kind, item.title, item.subject, item.status, json.encode(item.data) }
            or { item.kind, item.title, item.subject, item.status, json.encode(item.data), item.id } } }
    for _, stmt in ipairs(extra or {}) do statements[#statements + 1] = stmt end
    local ok, err
    if creating then ok, err = mdt.records.create(a, item.kind, item.id, statements, { visibility = 'internal', check = check })
    else ok, err = mdt.records.update(a, item.kind, item.id, statements, { check = check }) end
    if not ok then return nil, err end
    revision(a, item, creating and 'created' or 'updated')
    if item.kind == 'bolo' and (creating and item.status == 'open' or not creating and item.status ~= before) then
        announceBolo(item.id, item.subject, item.status == 'open')
    end
    return item
end
local function importVehicle(a, vin, record)
    local status = registrationStatus(nil, record, vin)
    if not status then return nil, 'integration_unavailable' end
    return save(a, { id = 'v:' .. vin, kind = 'vehicle', title = registrationTitle(record, vin),
        subject = vin, status = status, data = {} }, true)
end
-- Module-bound F1 writer; no callback status/payload is accepted here.
reconcile = function(a, item, callback)
    if busy[item.subject] or not policy.unsettled(item.status) then return item end
    local prior, detected, live = item.status, os.time(), nil
    -- A pending or unknown-outcome seizure the garage doesn't hold never happened (e.g. a crash mid-create).
    local neverHeld = prior == 'pending' or prior == 'needs_review'
    local settled = neverHeld and 'failed' or 'released'
    local committed = system.update('impound', item.id, { {
        query = [[UPDATE blue_mdt_vehicles_entries
            SET status=?,payload=JSON_SET(payload,'$.releasedAt',?,'$.reconciled',true]]
            .. (neverHeld and [[,'$.externalError','reconciled_not_held']] or '') .. [[),updated_at=NOW()
            WHERE id=? AND kind='impound' AND subject=? AND status=?
            AND JSON_EXTRACT(payload,'$.vehicleId')=?]],
        values = { settled, detected, item.id, item.subject, prior, item.data.vehicleId },
    } }, { reason = 'system:reconcile', check = function()
        local current = row(item.id)
        if not current or current.kind ~= 'impound' or current.subject ~= item.subject
            or current.status ~= prior or current.data.vehicleId ~= item.data.vehicleId
            or busy[item.subject] then return false, 'busy' end
        local status, problem = external('blue_garages', 'GetVehicleStatus', current.data.vehicleId)
        -- Plain nil: the vehicle is gone. The garage's 'not_found' after it never crosses to another resource.
        if not status and problem and problem ~= 'not_found' then return false, problem end
        live = status and status.status or 'not_found'
        return live == 'stored' or live == 'out' or live == 'not_found', 'busy'
    end })
    local latest = row(item.id) or item
    if committed and latest.status == settled then
        mdt.revisions.save(nil, 'impound', item.id, latest, { summary = 'system:reconcile' })
        mdt.audit.log(nil, { action = 'system:reconcile', record = ref('impound', item.id), result = true,
            details = { from = prior, status = settled, garageStatus = live, triggeredBy = a and a.citizenid, callback = callback or 'vehicles.impound.get' } })
        mdt.broadcastRecord('impound', item.id, 'vehicles.changed', { type = 'impound', id = item.id })
    end
    return latest
end
mdt.callback('vehicles.impound.resolve', { perm = 'vehicles.manage' }, function(a, data)
    local item, err = get(a, 'impound', data.id, 'edit')
    if not item then return nil, err end
    local reason = v.text(data.reason, 500)
    if not reason or not reason:match('%S') or (data.status ~= 'failed' and data.status ~= 'released' and data.status ~= 'active') then return nil, 'bad_request' end
    if not mdt.can(a, 'vehicles.manage', ref('impound', item.id)) then return nil, 'no_permission' end
    if busy[item.subject] or not policy.unsettled(item.status) then return nil, 'busy' end
    local status, problem = external('blue_garages', 'GetVehicleStatus', item.data.vehicleId)
    if not status and problem and problem ~= 'not_found' then return nil, problem end
    status = status or { status = 'not_found' }
    if status.status == 'transition' or status.status == 'quarantined' then return nil, 'busy' end
    if (status.status == 'impounded') ~= (data.status == 'active') then return nil, 'garage_status_conflict' end
    item.status = data.status; item.data.resolutionReason = reason
    if data.status ~= 'active' then item.data.releasedAt = os.time() end
    return save(a, item, false)
end)
local function newId() return MySQL.scalar.await('SELECT UUID()') end
local function recordJoin(kind)
    if kind == 'vehicle' then return '(SELECT record_type,record_id,NULL AS department_id,NULL AS author,visibility,acl FROM blue_mdt_records)' end
    return 'blue_mdt_records'
end
local function list(a, kind, data, openOnly)
    local page = v.page(data, 25)
    local where, params = mdt.sqlFilter(a, kind .. '.view', kind, 'r')
    local query = v.text(data.query or '', 64, true)
    if not query then return nil, 'bad_request' end
    if kind == 'vehicle' and GetResourceState('blue_vin') ~= 'started' then
        if not stock.available() or not mdt.can(a, 'vehicle.create', nil, { silent = true }) then return nil, 'integration_unavailable' end
        local result = v.pageResult({}, 0, page)
        result.stock = true
        return result
    end
    local plate = (kind == 'vehicle' or kind == 'bolo') and policy.plate(query)
    local subject, problem
    if plate and kind == 'vehicle' then
        subject, problem = vinByPlate(plate)
        if not subject and problem ~= 'not_found' then return nil, problem end
    elseif plate then
        subject = boloByPlate(a, plate)
    end
    where = where .. ' AND x.kind = ? AND (x.title LIKE ? OR x.subject LIKE ?'
    params[#params+1] = kind; params[#params+1] = v.like(query); params[#params+1] = v.like(query)
    if type(subject) == 'string' then
        where = where .. ' OR x.subject = ?'
        params[#params+1] = subject
    end
    where = where .. ')'
    if openOnly then where = where .. " AND x.status = 'open'" end
    local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_vehicles_entries x JOIN ' .. recordJoin(kind) .. ' r ON r.record_type=x.kind AND r.record_id=x.id WHERE ' .. where, params)
    local values = { table.unpack(params) }; values[#values+1] = page.perPage; values[#values+1] = page.offset
    local rows = MySQL.query.await('SELECT x.* FROM blue_mdt_vehicles_entries x JOIN ' .. recordJoin(kind) .. ' r ON r.record_type=x.kind AND r.record_id=x.id WHERE ' .. where .. ' ORDER BY x.updated_at DESC, x.id LIMIT ? OFFSET ?', values) or {}
    rows = mdt.filter(a, kind .. '.view', kind, rows)
    local vins, stockIds = {}, {}
    for _, item in ipairs(rows) do
        local vin = kind == 'vehicle' and item.subject or kind == 'bolo' and boloVin(item)
        if type(vin) == 'string' then vins[#vins+1] = vin end
        local id = kind == 'bolo' and stock.id(item.subject)
        if id then stockIds[#stockIds + 1] = id end
    end
    local known = vinRecords(vins)
    local registrations = stock.read(a, stockIds)
    local safe = {}
    for _, item in ipairs(rows) do
        item.data = v.json(item.payload, {}); item.payload = nil
        local visible = true
        if kind == 'vehicle' then
            local live = known[item.subject]
            visible = readableVin(live)
            if visible then
                item.title = registrationTitle(live, item.subject)
                item.status = registrationStatus(item.status, live, item.subject)
                visible = query == '' or item.title:lower():find(query:lower(), 1, true) ~= nil
            end
        elseif kind == 'bolo' and redactBolo(a, item, known, registrations) then
            -- Matched only through its hidden VIN: left out, so a search can't confirm that VIN has a BOLO.
            visible = query == '' or item.title:lower():find(query:lower(), 1, true) ~= nil
        end
        if visible and mdt.can(a, kind .. '.view', ref(kind, item.id)) then safe[#safe+1] = item end
    end
    local result = v.pageResult(safe, total, page)
    if kind == 'bolo' then result.stock = stock.running() end
    return result
end
for kind in pairs(kinds) do
    mdt.record(kind, {
        label = labels[kind], permission = kind, prefix = '#', icon = icons[kind],
        stewards = kind == 'vehicle' and { 'police' } or nil,
        envelopes = kind == 'vehicle' and function(ids)
            local out = {}
            for _, item in ipairs(MySQL.query.await("SELECT id FROM blue_mdt_vehicles_entries WHERE kind='vehicle' AND id IN (?)", { ids }) or {}) do
                out[item.id] = { visibility = 'internal' }
            end
            return out
        end or nil, route = { page = kind, param = 'id' },
        -- Earlier revisions carry the VIN (title, subject): none are served once it is scratched or unreadable.
        -- A BOLO's snapshots and changes keep every vehicle it ever named, so any one of those hides them all.
        hideRevisions = kind == 'vehicle' and function(id) return vinHidden(tostring(id):sub(3)) end
            or kind == 'bolo' and function(id)
                local current = row(id)
                local text = { current and ('"%s"'):format(current.subject) or '' }
                for _, rev in ipairs(MySQL.query.await("SELECT snapshot, changes FROM blue_mdt_revisions WHERE record_type='bolo' AND record_id=?", { tostring(id) }) or {}) do
                    text[#text+1] = rev.snapshot or ''; text[#text+1] = rev.changes or ''
                end
                local vins = {}
                for vin in table.concat(text, '\n'):gmatch('"v:(%w+)"') do vins[#vins+1] = vin end
                local known = vinRecords(vins)
                for _, vin in ipairs(vins) do if vinHidden(vin, known) then return true end end
                return false
            end or nil,
        info = function(ids)
            local out = {}
            local items = MySQL.query.await('SELECT id,title,status FROM blue_mdt_vehicles_entries WHERE kind=? AND id IN (?)', { kind, ids }) or {}
            local known
            if kind == 'vehicle' then
                local vins = {}
                for _, item in ipairs(items) do vins[#vins+1] = item.id:sub(3) end
                known = vinRecords(vins)
            end
            for _, item in ipairs(items) do
                local live = kind ~= 'vehicle' or known[item.id:sub(3)]
                if kind ~= 'vehicle' or readableVin(live) then
                    local title = kind == 'vehicle' and registrationTitle(live, item.id:sub(3)) or item.title
                    if kind == 'vehicle' then item.status = registrationStatus(item.status, live, item.id:sub(3)) end
                    out[item.id] = { title = title, subtitle = item.status }
                end
            end
            return out
        end,
        search = function(a, query, limit)
            local result = list(a, kind, { query = query, perPage = math.min(limit, 50) })
            local out = {}
            for _, item in ipairs(result and result.rows or {}) do out[#out+1] = { id = item.id, title = item.title, subtitle = item.status } end
            return out
        end,
    })
    mdt.callback('vehicles.' .. kind .. '.list', { perm = kind .. '.view', read = true }, function(a, data) return list(a, kind, data, data.open == true) end)
    mdt.callback('vehicles.' .. kind .. '.get', { perm = kind .. '.view', read = kind ~= 'impound' }, function(a, data)
        local id = data.id
        if kind == 'vehicle' and stock.id(id) then
            -- A Qbox row number alone never opens an owner lookup.
            local plate = policy.plate(data.plate)
            if not plate then return nil, 'bad_request' end
            return stockLookup(a, plate, id, true)
        end
        if kind == 'vehicle' and data.plate ~= nil then
            local plate = policy.plate(data.plate)
            if not plate then return nil, 'bad_request' end
            local vin, problem = vinByPlate(plate)
            if not vin then return nil, problem end
            id = 'v:' .. vin
        end
        local item, err = get(a, kind, id)
        if not item then return nil, err end
        if kind == 'vehicle' then
            local record, problem = external('blue_vin', 'GetRecord', item.subject)
            if not record then return nil, problem or 'not_found' end
            if type(record) ~= 'table' then return nil, 'integration_failed' end
            if record.scratched or record.status == 'scratched' then return { id = item.id, kind = kind, status = 'scratched', title = 'Scratched VIN', data = {} } end
            item.title = registrationTitle(record, item.subject)
            local stolen = external('blue_vin', 'IsStolen', item.subject)
            if type(stolen) ~= 'boolean' then return nil, 'integration_unavailable' end
            item.status = registrationStatus(item.status, record, item.subject, stolen)
            item.data = { vin = record.vin, plate = record.plate, owner = record.citizenid, model = record.model, stolen = stolen }
            -- A fleet car has no owner: its garage record names the department.
            local garage = not record.citizenid and record.vehicle_id and external('blue_garages', 'GetVehicleStatus', record.vehicle_id)
            if garage and garage.assignment == 'job' then
                local job = external('qbx_core', 'GetJob', garage.assignmentId)
                item.data.ownedBy = job and job.label or garage.assignmentId
            end
            item.bolos = openBolos(a, item.id)
            -- A report's plate check never opens a loan, security details or history.
            if data.summary == true then
                if not mdt.can(a, 'vehicle.view', ref('vehicle', item.id)) then return nil, 'restricted' end
                return { id = item.id, status = item.status, data = item.data, bolos = item.bolos }
            end
            local history = external('blue_vin', 'GetHistory', item.subject, { public = false })
            if not history then return nil, 'integration_unavailable' end
            item.smog = external('blue_mechanic', 'getSmogBand', record.plate) or nil
            item.history = {}; for i = math.max(1, #history-49), #history do item.history[#item.history+1] = history[i] end
            local vehicleId = record.vehicle_id
            if vehicleId and mdt.can(a, 'vehicle.security', ref('vehicle', item.id), { silent = true }) then
                local all = external('blue_vehiclekeys', 'GetVehicleSecurity', { vehicleId })
                item.security = type(all) == 'table' and (all[vehicleId] or all[tostring(vehicleId)]) or false
            end
            -- A loan is the owner's private business: each view by a holder is audited (refusals are not).
            if vehicleId and mdt.can(a, 'vehicle.finance', ref('vehicle', item.id), { silent = true }) then
                mdt.audit.log(a, { action = 'vehicles.vehicle.finance', permission = 'vehicle.finance', record = ref('vehicle', item.id), result = true })
                local loan, problem = external('blue_dealerships', 'GetFinance', vehicleId)
                if type(loan) == 'table' then
                    item.finance = { status = loan.status, total = loan.total, outstanding = loan.outstanding,
                        installment = loan.installment, paid = loan.paid_count, nextDue = loan.next_due }
                else item.finance = not problem and { status = 'none' } end -- false: unknown, never "no loan"
            end
            if vehicleId and mdt.can(a, 'impound.view', nil, { silent = true }) then
                item.impound = external('blue_garages', 'GetImpound', vehicleId) or nil
            end
        elseif kind == 'weapon' then
            item.data.owner = nil
            local page = v.page(data, 25)
            item.history = MySQL.query.await('SELECT citizenid,registered,UNIX_TIMESTAMP(observed_at) AS observed_at FROM blue_mdt_vehicles_owners WHERE weapon_id=? ORDER BY id DESC LIMIT ? OFFSET ?', { item.id, page.perPage, page.offset }) or {}
        elseif kind == 'impound' then
            item = reconcile(a, item)
            -- What the lot charges the owner now (lot fee + storage). Nothing once the vehicle has left the lot.
            local live = item.status == 'active' and external('blue_garages', 'GetImpound', item.data.vehicleId)
            item.fees = live and { base = live.fee, storage = live.storage, days = live.days, total = live.total } or nil
            item.policeHold = live and live.policeHold or nil
        elseif kind == 'bolo' then
            redactBolo(a, item)
        end
        if not mdt.can(a, kind .. '.view', ref(kind, item.id)) then return nil, 'no_permission' end
        local envelope = mdt.records.envelope(kind, item.id)
        item.visibility = envelope and envelope.visibility or 'restricted'
        item.tags = envelope and envelope.tags or {}
        item.can = {}
        for _, action in ipairs({ 'edit', 'delete', 'access', 'stolen', 'recovered', 'release' }) do
            item.can[action] = mdt.can(a, kind .. '.' .. action, ref(kind, item.id), { silent = true }) == true
        end
        item.can.hold = kind == 'vehicle' and item.can.edit and mdt.can(a, 'impound.hold', nil, { silent = true }) == true
        item.can.manage = kind == 'impound' and mdt.can(a, 'vehicles.manage', ref(kind, item.id), { silent = true }) and item.can.edit or false
        return item
    end)
end
-- Explicit acquisition creates a real MDT envelope; read/list callbacks never create records.
mdt.callback('vehicles.lookup', { perm = 'vehicle.create' }, function(a, data)
    local query = v.text(data.query, 32)
    if not query or #query > 17 then return nil, 'bad_request' end
    query = query:upper()
    local plate = policy.plate(query)
    if #query ~= 17 and not plate then return nil, 'bad_request' end
    if data.stockOnly == true and not plate then return nil, 'bad_request' end
    if plate and (data.stockOnly == true or GetResourceState('blue_vin') == 'missing') then
        return stockLookup(a, plate, nil, data.stockOnly ~= true)
    end
    local vin, problem = query, nil
    if plate then
        vin, problem = vinByPlate(plate)
        if not vin then return nil, problem end
    end
    local record, err = external('blue_vin', 'GetRecord', vin)
    if not record then return nil, err or 'not_found' end
    if type(record) ~= 'table' then return nil, 'integration_failed' end
    if record.scratched or record.status == 'scratched' then return { scratched = true } end
    if type(record.plate) ~= 'string' or (plate and policy.plate(record.plate) ~= plate)
        or (record.vin and record.vin ~= vin) then return nil, 'integration_failed' end
    local id = 'v:' .. vin
    local existing = row(id)
    if existing then
        local item, why = get(a, 'vehicle', id)
        if not item then return nil, why end
        item.status = registrationStatus(item.status, record, vin)
        return item
    end
    if not mdt.can(a, 'vehicle.view') then return nil, 'no_permission' end
    return importVehicle(a, vin, record)
end)
for _, action in ipairs({ 'stolen', 'recovered' }) do
    mdt.callback('vehicles.' .. action, { perm = 'vehicle.' .. action }, function(a, data)
        local item, err = get(a, 'vehicle', data.id, action)
        if not item then return nil, err end
        if not mdt.can(a, 'vehicle.edit', ref('vehicle', item.id)) then return nil, 'no_permission' end
        local record = external('blue_vin', 'GetRecord', item.subject)
        if not record or record.scratched then return nil, 'not_found' end
        if not mdt.can(a, 'vehicle.' .. action, ref('vehicle', item.id)) or not mdt.can(a, 'vehicle.edit', ref('vehicle', item.id)) then return nil, 'no_permission' end
        local prior = item.status
        item.status = action .. '_pending'
        local prepared, prepareErr = save(a, item, false)
        if not prepared then return nil, prepareErr end
        if not mdt.can(a, 'vehicle.' .. action, ref('vehicle', item.id)) or not mdt.can(a, 'vehicle.edit', ref('vehicle', item.id)) then return nil, 'no_permission' end
        local ok, problem = external('blue_vin', action == 'stolen' and 'ReportStolen' or 'MarkRecovered', item.subject, a.citizenid)
        if not ok then
            if ok == false then item.status = prior; save(a, item, false) end
            return nil, problem or 'integration_failed'
        end
        item.status = action
        return save(a, item, false)
    end)
end
mdt.callback('vehicles.bolo.save', { custom = true, reason = 'Create checks bolo.create; edits check bolo.edit against the existing envelope.' }, function(a, data)
    local title = v.text(data.title, 160)
    local subjectType = data.subjectType
    if not title or (subjectType ~= 'person' and subjectType ~= 'vehicle') then return nil, 'bad_request' end
    local target = v.id(data.subject)
    if not target then return nil, 'bad_request' end
    local item, err
    if data.id then item, err = get(a, 'bolo', data.id, 'edit'); if not item then return nil, err end end
    local check
    if subjectType == 'vehicle' and stock.id(target) then
        local plate = policy.plate(data.plate)
        if not plate then return nil, 'bad_request' end
        check = function(actor)
            local registration, problem = stockLookup(actor, plate, target)
            return registration ~= nil, problem
        end
    elseif not mdt.can(a, (subjectType == 'person' and 'people' or 'vehicle') .. '.view', ref(subjectType, target)) then return nil, 'no_permission' end
    local status = data.status or 'open'
    if status ~= 'open' and status ~= 'closed' then return nil, 'bad_request' end
    local id = item and item.id or newId()
    local details = item and item.data or {}; details.subjectType = subjectType
    return save(a, { id = id, kind = 'bolo', title = title, subject = target, status = status, data = details }, item == nil, nil, check)
end)
-- Editors can retire a vehicle alert even when its registration is withheld.
-- Only status changes. Neither the reply nor its announcement carries the subject.
mdt.callback('vehicles.bolo.close', { perm = 'bolo.edit' }, function(a, data)
    local id = v.id(data.id)
    if not id then return nil, 'bad_request' end
    return mdt.records.lock('bolo', id, function()
        local item, err = get(a, 'bolo', id, 'edit')
        if not item then return nil, err end
        if not boloVin(item) and not stock.id(item.subject) then return nil, 'bad_request' end
        if item.status == 'closed' then return true end
        local ok, problem = mdt.records.update(a, 'bolo', id, { {
            query = "UPDATE blue_mdt_vehicles_entries SET status='closed',updated_at=NOW() WHERE id=? AND kind='bolo'",
            values = { id },
        } })
        if not ok then return nil, problem end
        revision(a, { kind = 'bolo', id = id, status = 'closed' }, 'updated')
        announceBolo(id, nil, false)
        return true
    end)
end)
mdt.doc('bolo.notes', { label = 'BOLO details', record = 'bolo', view = 'bolo.view', edit = 'bolo.edit' })
mdt.callback('vehicles.bolo.delete', { perm = 'bolo.delete' }, function(a, data)
    local item, err = get(a, 'bolo', data.id, 'delete')
    if not item then return nil, err end
    mdt.revisions.save(a, 'bolo', item.id, item, { summary = 'Deleted' })
    -- Checked deletion removes revision rows; audit preserves the final snapshot.
    mdt.audit.log(a, { action = 'vehicles.bolo.delete', record = ref('bolo', item.id), details = item })
    local readers = mdt.readers('bolo', item.id)
    local ok, problem = mdt.records.delete(a, 'bolo', item.id, { { query = 'DELETE FROM blue_mdt_vehicles_entries WHERE id=? AND kind=?', values = { item.id, 'bolo' } } })
    if ok then mdt.pushActors(readers, 'vehicles.changed', { type = 'bolo', id = item.id, deleted = true }) end
    return ok, problem
end)
mdt.stats.provide('bolos.open', function(a)
    local where, params = mdt.sqlFilter(a, 'bolo.view', 'bolo', 'r')
    return { value = MySQL.scalar.await([[SELECT COUNT(*) FROM blue_mdt_vehicles_entries x JOIN blue_mdt_records r
        ON r.record_type=x.kind AND r.record_id=x.id WHERE ]] .. where .. " AND x.kind='bolo' AND x.status='open'", params) or 0 }
end, 'bolo.view')

local function lots()
    local all, err = external('blue_garages', 'GetImpoundLots')
    if not all then return nil, err end
    local out = {}; for i = 1, math.min(#all, 50) do out[#out+1] = all[i] end
    return out
end
mdt.callback('vehicles.impound.options', { perm = 'impound.view', read = true }, function()
    local all, err = lots(); if not all then return nil, err end
    local safe = {}; for _, lot in ipairs(all) do safe[#safe+1] = { key = lot.key, label = lot.label } end
    return { lots = safe, reasons = reasons }
end)
local function nearby(a, netid)
    netid = v.int(netid, 1, 2147483647)
    local entity = netid and NetworkGetEntityFromNetworkId(netid)
    local ped = GetPlayerPed(a.source)
    if not entity or entity == 0 or not DoesEntityExist(entity) or GetEntityType(entity) ~= 2 or ped == 0 then return nil end
    if GetEntityRoutingBucket(entity) ~= GetPlayerRoutingBucket(a.source)
        or not policy.near(GetEntityCoords(ped), GetEntityCoords(entity), 6) then return nil end
    for seat = -1, 15 do if GetPedInVehicleSeat(entity, seat) ~= 0 then return nil end end
    return entity
end
mdt.callback('vehicles.impound.create', { perm = 'impound.create' }, function(a, data)
    if not mdt.can(a, 'impound.edit') or not mdt.access.heldBy(a, 'impound.create', { police = true, doj = true }) then return nil, 'no_permission' end
    local entity = nearby(a, data.netid)
    local reason = reasons[data.reason]
    if not entity or not reason then return nil, 'bad_request' end
    local all, err = lots(); if not all then return nil, err end
    local lot
    for _, candidate in ipairs(all) do if candidate.key == data.lot then lot = candidate end end
    if not lot then return nil, 'bad_request' end
    local inZone = false
    for _, zone in ipairs(lot.dropOff or {}) do
        if policy.near(GetEntityCoords(entity), zone, tonumber(zone.radius) or 5) then inZone = true end
    end
    if not inZone then return nil, 'outside_impound_zone' end
    local vin = external('blue_vin', 'GetEntityVin', entity)
    local record = vin and external('blue_vin', 'GetRecord', vin)
    if not record or record.scratched or not record.vehicle_id then return nil, 'unidentified_vehicle' end
    local vehicleId = 'v:' .. vin
    local previous = MySQL.query.await("SELECT id FROM blue_mdt_vehicles_entries WHERE kind='impound' AND subject=? AND status IN ('pending','active','releasing','needs_review') LIMIT 5", { vehicleId })
    for _, entry in ipairs(previous or {}) do
        local old = row(entry.id)
        if not old or old.kind ~= 'impound' or old.subject ~= vehicleId then return nil, 'busy' end
        old = reconcile(a, old, 'vehicles.impound.create')
        if old.status ~= 'released' and old.status ~= 'failed' then return nil, 'busy' end
    end
    local vehicle, problem
    if not row(vehicleId) then
        if not mdt.can(a, 'vehicle.create') or not mdt.can(a, 'vehicle.view') then return nil, 'no_permission' end
        vehicle, problem = importVehicle(a, vin, record)
    else vehicle, problem = get(a, 'vehicle', vehicleId) end
    if not vehicle then return nil, problem end
    if busy[vehicleId] then return nil, 'busy' end
    busy[vehicleId] = true
    local ran, result, failure = pcall(function()
        local id = newId()
        if nearby(a, data.netid) ~= entity then return nil, 'bad_request' end
        local item, issue = save(a, { id = id, kind = 'impound', title = vehicle.title, subject = vehicleId, status = 'pending', data = {
            vehicleId = record.vehicle_id, lot = lot.key, reason = data.reason, fee = reason.fee, started = os.time(),
            displayedPlate = policy.plate(GetVehicleNumberPlateText(entity)), registeredPlate = record.plate,
        } }, true)
        if not item then return nil, issue end
        if not mdt.can(a, 'impound.create') or not mdt.can(a, 'impound.edit', ref('impound', id)) or nearby(a, data.netid) ~= entity then
            item.status = 'failed'; item.data.externalError = 'validation_changed'; save(a, item, false)
            return nil, 'no_permission'
        end
        local outcome, exportErr = external('blue_garages', 'ImpoundVehicle', entity, {
            lot = lot.key, reason = reason.label, fee = reason.fee, hours = reason.hours, actorCitizenid = a.citizenid, actorLabel = a.name, orderId = id,
        })
        item.status = outcome and outcome.ok and 'active' or policy.outcome(exportErr or (outcome and outcome.code))
        item.data.externalError = exportErr or (outcome and outcome.code)
        if outcome and outcome.removed then item.status = 'failed'; item.data.externalError = 'removed_unregistered' end
        local saved, saveErr = save(a, item, false)
        if not saved then return nil, saveErr end
        if item.status ~= 'active' then return nil, item.data.externalError or 'integration_failed' end
        -- Only BOLOs editable by this actor are closed; never bypass another department's ownership.
        local where, params = mdt.sqlFilter(a, 'bolo.view', 'bolo', 'r')
        params[#params+1] = vehicleId
        local matching = MySQL.query.await([[SELECT x.id FROM blue_mdt_vehicles_entries x JOIN blue_mdt_records r
            ON r.record_type='bolo' AND r.record_id=x.id WHERE ]] .. where .. " AND x.kind='bolo' AND x.subject=? AND x.status='open' LIMIT 50", params) or {}
        for _, match in ipairs(matching) do
            local bolo = get(a, 'bolo', match.id, 'edit')
            if bolo then bolo.status = 'closed'; bolo.data.resolvedBy = id; save(a, bolo, false) end
        end
        return saved
    end)
    busy[vehicleId] = nil
    if not ran then return nil, 'integration_failed' end
    return result, failure
end)
mdt.callback('vehicles.impound.release', { perm = 'impound.release' }, function(a, data)
    local item, err = get(a, 'impound', data.id, 'release')
    if not item then return nil, err end
    item = reconcile(a, item, 'vehicles.impound.release')
    if item.status ~= 'active' then return nil, 'busy' end
    if not mdt.can(a, 'impound.edit', ref('impound', item.id)) then return nil, 'no_permission' end
    if busy[item.subject] then return nil, 'busy' end
    busy[item.subject] = true
    local ran, result, problem = pcall(function()
        -- Another release may have completed during the permission checks.
        local current = row(item.id)
        if not current or current.status ~= 'active' or current.subject ~= item.subject then return nil, 'busy' end
        item = current
        item.status = 'releasing'
        item.data.externalError = nil
        local saved, issue = save(a, item, false); if not saved then return nil, issue end
        local ok, refusal
        if mdt.can(a, 'impound.release', ref('impound', item.id)) then
            -- The lot checks the real officer's staff rights.
            ok, refusal = external('blue_garages', 'ReleaseImpound', a.source, item.data.vehicleId)
        else
            refusal = 'no_permission'
        end
        if ok ~= true then
            -- A refused release leaves the existing seizure intact. Keep an
            -- uncertain attempt in 'releasing' so reconciliation can only settle
            -- it as released, never as a seizure that failed to take place.
            if policy.outcome(refusal) == 'failed' then item.status = 'active' end
            item.data.externalError = refusal or 'integration_failed'
            local recorded, failure = save(a, item, false)
            if not recorded then return nil, failure end
            return nil, item.data.externalError
        end
        item.status = 'released'
        item.data.releasedAt, item.data.feesWaived = os.time(), true
        return save(a, item, false)
    end)
    busy[item.subject] = nil
    if not ran then return nil, 'integration_failed' end
    return result, problem
end)

-- The hold lives in blue_garages: the owner can't collect and lot staff can't release while it is set.
mdt.callback('vehicles.impound.hold', { perm = 'impound.hold' }, function(a, data)
    local hold = v.bool(data.hold)
    local reason = hold and v.text(data.reason, 500) or nil
    if hold and (not reason or not reason:match('%S')) then return nil, 'bad_request' end
    local item, err = get(a, 'vehicle', data.id, 'edit')
    if not item then return nil, err end
    local record = external('blue_vin', 'GetRecord', item.subject)
    if not record or record.scratched or not record.vehicle_id then return nil, 'not_found' end
    if not mdt.can(a, 'impound.hold') or not mdt.can(a, 'vehicle.edit', ref('vehicle', item.id)) then return nil, 'no_permission' end
    local ok, problem = external('blue_garages', 'SetPoliceHold', record.vehicle_id, hold and { by = a.citizenid, label = a.name, reason = reason } or nil)
    if not ok then return nil, problem or 'integration_failed' end
    mdt.revisions.save(a, 'vehicle', item.id, { policeHold = hold, reason = reason }, { summary = hold and 'Police hold set' or 'Police hold lifted' })
    mdt.audit.log(a, { action = 'vehicles.impound.hold', permission = 'impound.hold', record = ref('vehicle', item.id), details = { hold = hold, reason = reason } })
    mdt.broadcastRecord('vehicle', item.id, 'vehicles.changed', { type = 'vehicle', id = item.id })
    return true
end)

-- Status changes no MDT user made (garages, blue_vin), through the module's system writer. `verify` rechecks the
-- outside world under the record lock, so a spoofed event changes nothing. `path` is a constant from this file.
local function systemSet(kind, id, to, reason, note, path, verify)
    local current = row(id)
    if not current or current.kind ~= kind or current.status == to then return end
    local committed = system.update(kind, id, { {
        query = [[UPDATE blue_mdt_vehicles_entries SET status=?, payload=JSON_SET(payload,']] .. path .. [[',?), updated_at=NOW()
            WHERE id=? AND kind=? AND status=?]],
        values = { to, note, id, kind, current.status },
    } }, { reason = reason, check = function()
        local latest = row(id)
        if not latest or latest.status ~= current.status then return false, 'busy' end
        return verify() == true, 'not_verified'
    end })
    if not committed then return end
    -- No title in the snapshot: a scratched vehicle's VIN must not reach its history.
    mdt.revisions.save(nil, kind, id, { status = to, note = note }, { summary = reason })
    mdt.audit.log(nil, { action = reason, record = ref(kind, id), result = true, details = { from = current.status, status = to } })
    mdt.broadcastRecord(kind, id, 'vehicles.changed', { type = kind, id = id })
    if kind == 'bolo' then announceBolo(id, current.subject, to == 'open') end
    return true
end

-- Any impound (lot staff, tow drivers, the MDT) closes the vehicle's open BOLOs.
local function closeBolos(event)
    local vehicleId = type(event) == 'table' and math.tointeger(tonumber(event.vehicleId))
    if not vehicleId then return end
    -- Internal match only: GetVin returns a scratched car's real VIN, which is never shown.
    local vin = external('blue_vin', 'GetVin', vehicleId)
    if type(vin) ~= 'string' then return end
    local resolvedBy = v.text(tostring(event.orderId or event.operationId or 'impound'), 64) or 'impound'
    for _, bolo in ipairs(MySQL.query.await("SELECT id FROM blue_mdt_vehicles_entries WHERE kind='bolo' AND subject=? AND status='open' LIMIT 50", { 'v:' .. vin }) or {}) do
        systemSet('bolo', bolo.id, 'closed', 'system:impound', resolvedBy, '$.resolvedBy', function()
            local status = external('blue_garages', 'GetVehicleStatus', vehicleId)
            return type(status) == 'table' and status.status == 'impounded'
        end)
    end
end
local function registerHooks()
    -- Never awaits inside the garage's commit path: the work runs on its own thread.
    external('blue_garages', 'RegisterHook', 'afterImpound', function(event) CreateThread(function() closeBolos(event) end) end)
end
registerHooks()
-- Not onResourceStart: there this resource still calls the stopped garage's cached export.
AddEventHandler('onServerResourceStart', function(name) if name == 'blue_garages' then registerHooks() end end)

-- blue_vin changes made outside the MDT (/vinstolen, other scripts, scratching). Server events: only the VIN is
-- taken, the state is read from blue_vin. `via` only skips the MDT's own changes (spoofing it changes nothing).
AddEventHandler('blue_vin:stolenChanged', function(vin, _, _, via)
    if type(vin) ~= 'string' or via == 'blue_mdt' then return end
    CreateThread(function()
        local stolen = external('blue_vin', 'IsStolen', vin)
        if type(stolen) ~= 'boolean' then return end
        local id = 'v:' .. vin
        systemSet('vehicle', id, stolen and 'stolen' or 'recovered', 'system:vin', 'blue_vin', '$.systemNote', function()
            if external('blue_vin', 'IsStolen', vin) ~= stolen then return false end
            -- Only a stolen record is recovered: a clean one stays as it is.
            local latest = row(id)
            if not latest or latest.status == 'stolen_pending' or latest.status == 'recovered_pending' then return false end
            return stolen or latest.status == 'stolen'
        end)
    end)
end)
AddEventHandler('blue_vin:scratched', function(vin)
    if type(vin) ~= 'string' then return end
    CreateThread(function()
        systemSet('vehicle', 'v:' .. vin, 'scratched', 'system:vin', 'scratched', '$.systemNote', function()
            local record = external('blue_vin', 'GetRecord', vin)
            return type(record) == 'table' and record.scratched == true
        end)
    end)
end)

-- Registry observations come only from the officer's own inventory. No global locator here.
mdt.callback('vehicles.weapon.observe', { perm = 'weapon.create' }, function(a, data)
    local serial = v.id(data.serial)
    if not serial or #serial > 62 then return nil, 'bad_request' end
    local items, err = external('ox_inventory', 'GetInventoryItems', a.source)
    if not items then return nil, err or 'inventory_unavailable' end
    local matches = {}
    for _, item in pairs(items) do
        if type(item.name) == 'string' and item.name:upper():match('^WEAPON_') and item.metadata and item.metadata.serial == serial then matches[#matches+1] = item end
    end
    if #matches ~= 1 then return nil, 'not_found' end
    local holder = matches[1]
    local registered = v.text(holder.metadata.registered or '', 100, true) or ''
    local id = 'w:' .. serial
    local old = row(id)
    local extra = { { query = 'INSERT INTO blue_mdt_vehicles_owners (weapon_id,citizenid,registered) VALUES (?,?,?)', values = { id, a.citizenid, registered } } }
    return save(a, { id = id, kind = 'weapon', title = holder.name .. ' / ' .. serial, subject = serial, status = 'registered',
        data = { registered = registered, model = holder.name } }, old == nil, extra)
end)

-- One bounded live scan at a time; no offline players.inventory JSON scans.
local locateBusy, cooldown, observations = false, {}, {}
mdt.callback('vehicles.weapon.locate', { perm = 'weapons.locate' }, function(a, data)
    local serial, reason = v.id(data.serial), v.text(data.reason, 500)
    if not serial or #serial > 62 or not reason or not reason:match('%S') then return nil, 'bad_request' end
    if not mdt.can(a, 'weapons.locate') then return nil, 'no_permission' end
    local function auditOutcome(outcome, holder)
        mdt.audit.log(a, { action = 'vehicles.weapon.locate', permission = 'weapons.locate',
            result = holder ~= nil, details = { serial = serial, reason = reason, outcome = outcome,
                citizenid = holder and holder.citizenid or nil } })
    end
    if locateBusy or (cooldown[a.citizenid] or 0) > os.time() then
        auditOutcome('rate_limited'); return nil, 'rate_limited'
    end
    for cid, untilTime in pairs(cooldown) do if untilTime <= os.time() then cooldown[cid] = nil end end
    cooldown[a.citizenid] = os.time() + 10
    local cached = observations[serial]
    if cached and cached.expires > os.time() and mdt.can(a, 'people.view', ref('person', cached.citizenid)) then
        auditOutcome('cached', cached)
        return { citizenid = cached.citizenid, observedAt = cached.observedAt }
    end
    locateBusy = true
    local ok, result, err = pcall(function()
        local players, problem = external('qbx_core', 'GetPlayersData')
        if not players then return nil, problem or 'integration_unavailable' end
        local count, candidates, incomplete = 0, {}, false
        for key, player in pairs(players) do
            count = count + 1
            if count > 256 then return nil, 'scan_limit' end
            if count % 8 == 1 then Wait(0) end
            local items = external('ox_inventory', 'GetInventoryItems', player.source or tonumber(key))
            if not items then incomplete = true end
            for _, item in pairs(items or {}) do
                if type(item.name) == 'string' and item.name:upper():match('^WEAPON_') and item.metadata and item.metadata.serial == serial then
                    candidates[#candidates+1] = player.citizenid
                end
            end
        end
        if not mdt.can(a, 'weapons.locate') then return nil, 'no_permission' end
        if incomplete then return nil, 'inventory_unavailable' end
        if #candidates ~= 1 or not mdt.can(a, 'people.view', ref('person', candidates[1])) then return nil, 'not_found' end
        -- Indexed by serial, bounded and short-lived; locator cache is never exposed by registry reads.
        local size = 0
        for key, observation in pairs(observations) do
            if observation.expires <= os.time() then observations[key] = nil else size = size + 1 end
        end
        if size >= 128 then observations = {} end
        observations[serial] = { citizenid = candidates[1], observedAt = os.time(), expires = os.time() + 10 }
        return { citizenid = candidates[1], observedAt = os.time() }
    end)
    locateBusy = false
    auditOutcome(ok and (result and 'found' or err or 'not_found') or 'integration_failed', ok and result or nil)
    if not ok then return nil, 'integration_failed' end
    return result, err
end)
require('modules.vehicles.dispatch')(mdt, exports)
return { nearby = nearby, reasons = reasons }
