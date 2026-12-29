local mdt = require 'server.mdt'
local v = mdt.validate
local config = require 'modules.people.config'
local function permission(name, label, defaults, description)
    mdt.permission(name, label, description or label .. '.', { category = 'People', default = defaults })
end
local reader = { police = 0, doj = 0 }
local supervisor = { police = 2, doj = 1 }
permission('people.view', 'View citizens', reader, 'Open a citizen profile and search by name or citizen ID.')
permission('people.fingerprints', 'View fingerprints', reader, 'Show a fingerprint on the citizen profile.')
permission('people.licenses_view', 'View licences', reader, 'Read the licence types and their current status.')
permission('people.vehicles', 'View registered vehicles', reader, 'List vehicles belonging to a citizen.')
permission('people.properties', 'View properties', reader, 'See property records associated with a citizen.')
permission('people.custody', 'View custody status', reader, 'See jail time and ankle monitor status.')
permission('people.manage', 'Manage People settings')
permission('people_settings.create', 'Initialise People settings')
permission('people_settings.edit', 'Save People settings')
mdt.record('people_settings', { permission = 'people_settings', label = 'People settings', info = function()
    return { fines = { title = 'Fine destination' }, negotiations = { title = 'Plea deals' } }
end })
permission('sentences.collect', 'Collect outstanding fines', supervisor)
permission('sentences.jail', 'Apply recorded jail time', supervisor)
permission('people.edit', 'Edit citizen records', supervisor, 'Update the photo, notes and other editable fields on a citizen profile.')
permission('people.licenses', 'Grant or revoke licences', supervisor, 'Requires Edit citizen records and a licence type enabled for editing.')
permission('people.access', 'Manage citizen record access', nil, 'Choose which staff can open a citizen record.')
permission('people.seal', 'Access sealed citizen records')
permission('people.publish', 'Publish citizen records')
permission('warrants.view', 'View warrants', reader, 'View arrest and search warrants available to the department.')
permission('warrants.create', 'Issue and sign warrants', supervisor, 'Issue a warrant or decide another officer’s request. You cannot sign your own request.')
permission('warrants.edit', 'Update warrant status', supervisor, 'Mark warrants served, close them or confirm expiry.')
permission('warrants.access', 'Manage warrant access', nil, 'Choose who can read a warrant.')
permission('warrants.seal', 'Access sealed warrants')
permission('warrants.publish', 'Publish warrants')
permission('warrants.request', 'Request and serve warrants', { police = 1, doj = 1 }, 'Submit a request for signature, withdraw it or mark an open warrant served.')
permission('sentences.view', 'View sentences', reader, 'Read charges, fines and jail time recorded for a citizen.')
permission('sentences.create', 'Record sentences', supervisor, 'Record charges and apply the calculated fines and jail terms.')
permission('sentences.edit', 'Edit sentences', supervisor)
permission('sentences.access', 'Manage sentence access', nil, 'Choose who can read a sentence.')
permission('sentences.seal', 'Access sealed sentences')
permission('sentences.publish', 'Publish sentences')
permission('sentences.reduce', 'Reduce sentencing totals', { police = 3, doj = 2 }, 'Apply a reduction of up to 50 percent.')
permission('sentences.expunge', 'Expunge settled sentences', nil, 'Allow on-duty justice staff to record an expungement order with a reason.')
permission('sentences.expunged', 'Review expungement orders', nil, 'Allow justice administrators to review a citizen’s judicial orders and reasons.')
permission('sentences.restore', 'Restore expunged sentences', nil, 'Allow justice administrators with register access to reverse an order with a reason.')
mdt.record('person', { route = { page = 'person', param = 'id' } })
mdt.doc('person.notes', { label = 'Citizen notes', record = 'person', view = 'people.view', edit = 'people.edit' })
mdt.upload.purpose('person.mugshot', { permission = 'people.edit' })

local orders = require 'modules.people.expungement'
local tables = { warrant = 'blue_mdt_people_warrants', sentence = 'blue_mdt_people_sentences' }
local perms = { warrant = 'warrants', sentence = 'sentences' }
for _, kind in ipairs({ 'warrant', 'sentence' }) do
    local tableName = tables[kind]
    local active = kind == 'sentence' and ' AND expunged_at IS NULL' or ''
    mdt.record(kind, {
        label = kind, permission = perms[kind], prefix = '#', icon = 'file',
        envelopes = kind == 'sentence' and orders.envelopes or nil,
        route = { page = 'people-' .. kind, param = 'id' },
        info = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, title FROM ' .. tableName .. ' WHERE id IN (?)' .. active, { ids }) or {}) do
                out[row.id] = { title = row.title, subtitle = kind }
            end
            return out
        end,
        search = function(_, query, limit)
            return MySQL.query.await('SELECT id, title FROM ' .. tableName .. ' WHERE title LIKE ?' .. active .. ' ORDER BY created_at DESC LIMIT ?', { v.like(query), limit }) or {}
        end,
    })
end
local function ref(kind, id) return { type = kind, id = id } end
local function allowed(a, perm, kind, id, silent) return mdt.can(a, perm, ref(kind, id), silent and { silent = true } or nil) end
local function changed(a, kind, id, snapshot, summary)
    mdt.revisions.save(a, kind, id, snapshot, { summary = summary or 'People record saved' })
    mdt.audit.log(a, { action = 'people.saved', record = ref(kind, id) })
    -- A warrant or sentence id goes only to who may view that record, not to every reader of the citizen (polish-1 P1-1).
    if kind ~= 'person' then return mdt.broadcastRecord(kind, id, 'people.changed', { id = id }) end
    mdt.broadcast('people.changed', { id = id }, function(actor) return allowed(actor, 'people.view', 'person', id, true) end)
end
local function person(a, raw, perm)
    local id = v.citizenid(raw)
    if not id then return nil, 'bad_request' end
    if not allowed(a, perm or 'people.view', 'person', id) then return nil, 'no_permission' end
    local row = MySQL.single.await('SELECT citizenid, charinfo, metadata, job FROM players WHERE citizenid = ?', { id })
    if not row then return nil, 'not_found' end
    if not allowed(a, perm or 'people.view', 'person', row.citizenid) then return nil, 'no_permission' end
    return row
end
local function name(row)
    local info = v.json(row.charinfo, {})
    return (info.firstname or '') .. ' ' .. (info.lastname or '')
end
local function append(a, b) for _, value in ipairs(b) do a[#a + 1] = value end return a end

-- A running phone resource does not guarantee the Blue-Box SIM schema. The
-- registered charinfo number and the live export work independently of it.
local function hasSimCards()
    if GetResourceState('qbx_phone') ~= 'started' then return false end
    local ok, count = pcall(MySQL.scalar.await, [[SELECT COUNT(*) FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'qbx_phone_simcards'
        AND COLUMN_NAME IN ('citizenid', 'number', 'last_used')]])
    return ok and tonumber(count) == 3
end

mdt.callback('people.search', { perm = 'people.view', read = true }, function(a, data)
    local page = v.page(data, 25)
    local query = v.text(data.query, 64, true) or ''
    local digits = query:gsub('%D', '')
    local searchSims = #digits >= 3 and hasSimCards()
    local policy, params = mdt.sqlFilter(a, 'people.view', 'person', 'r')
    local q = v.like(query)
    local search = "p.citizenid LIKE ? OR CONCAT(JSON_VALUE(p.charinfo,'$.firstname'),' ',JSON_VALUE(p.charinfo,'$.lastname')) LIKE ? OR JSON_VALUE(p.charinfo,'$.phone') LIKE ?"
    append(params, { q, q, q })
    if searchSims then
        -- qbx_phone stores SIM numbers as digits only; the SIM's last user is its citizen.
        search = search .. ' OR EXISTS (SELECT 1 FROM qbx_phone_simcards s WHERE s.citizenid=p.citizenid AND s.number LIKE ?)'
        params[#params + 1] = v.like(digits)
    end
    if mdt.can(a, 'people.fingerprints', nil, { silent = true }) then
        local fpPolicy, fpParams = mdt.sqlFilter(a, 'people.fingerprints', 'person', 'r')
        search = search .. " OR ((" .. fpPolicy .. ") AND JSON_VALUE(p.metadata,'$.fingerprint') LIKE ?)"
        append(params, fpParams); params[#params + 1] = q
    end
    local base = [[ FROM players p
        JOIN (SELECT p2.citizenid AS record_id, st2.department_id, st2.author,
        COALESCE(st2.visibility,'internal') AS visibility, COALESCE(st2.acl,'{}') AS acl
        FROM players p2 LEFT JOIN blue_mdt_records st2 ON st2.record_type='person' AND st2.record_id=p2.citizenid) r ON r.record_id=p.citizenid
        WHERE ]] .. policy .. ' AND (' .. search .. ')'
    local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
    local rows = MySQL.query.await('SELECT p.citizenid, p.charinfo' .. base .. ' ORDER BY p.citizenid LIMIT ? OFFSET ?', append({ table.unpack(params) }, { page.perPage, page.offset })) or {}
    local out = {}
    for _, row in ipairs(mdt.filter(a, 'people.view', 'person', rows, 'citizenid')) do
        do
            out[#out + 1] = { citizenid = row.citizenid, name = name(row), dob = v.json(row.charinfo, {}).birthdate }
        end
    end
    if not mdt.can(a, 'people.view') then return nil, 'no_permission' end
    return v.pageResult(out, total, page)
end)

local overview = require 'modules.people.overview'
mdt.callback('people.timeline', { perm = 'people.view', read = true }, function(a, data)
    local row, err = person(a, data.id)
    if not row then return nil, err end
    local events = overview.timeline(a, row.citizenid)
    if not allowed(a, 'people.view', 'person', row.citizenid) then return nil, 'no_permission' end
    return events
end)
local function mayCreate(a, perm, options)
    if not mdt.can(a, perm, nil, options) then return false end
    if a.superadmin then return true end
    -- Match the primary department that will own the new record.
    if not mdt.access.isSteward('person', a.primary) then return false end
    for _, department in ipairs(mdt.granting(a, perm)) do if department == a.primary then return true end end
    return false
end

mdt.callback('people.profile', { perm = 'people.view', read = true }, function(a, data)
    local row, err = person(a, data.id)
    if not row then return nil, err end
    local info, metadata, job = v.json(row.charinfo, {}), v.json(row.metadata, {}), v.json(row.job, {})
    if GetResourceState('qbx_core') == 'started' then
        local online, player = pcall(function() return exports.qbx_core:GetPlayerByCitizenId(row.citizenid) end)
        if online and player and player.PlayerData.citizenid == row.citizenid then metadata = player.PlayerData.metadata or metadata end
    end
    local phoneSource = 'Registered charinfo (possibly outdated)'
    if GetResourceState('qbx_phone') == 'started' then
        local src = mdt.sourceOf(row.citizenid)
        if src then
            local ok, number = pcall(function() return exports.qbx_phone:GetPhoneNumber(src) end)
            if ok and (type(number) == 'number' or v.text(number, 64)) and mdt.sourceOf(row.citizenid) == src then
                info.phone, phoneSource = number, 'Active qbx_phone SIM'
            end
        end
        if phoneSource ~= 'Active qbx_phone SIM' and hasSimCards() then
            local ok, number = pcall(MySQL.scalar.await, 'SELECT number FROM qbx_phone_simcards WHERE citizenid=? ORDER BY last_used IS NULL, last_used DESC LIMIT 1', { row.citizenid })
            if ok and number then info.phone, phoneSource = number, 'Last used qbx_phone SIM' end
        end
    end
    local custody
    if allowed(a, 'people.custody', 'person', row.citizenid, true) then
        custody = { monitor = metadata.tracker == true }
        if GetResourceState('xt-prison') == 'started' then
            local src = mdt.sourceOf(row.citizenid)
            local ok, months = pcall(function()
                if src then return Player(src).state.jailTime end
                return MySQL.scalar.await('SELECT jailtime FROM xt_prison WHERE identifier=?', { row.citizenid })
            end)
            custody.jailMonths = ok and (tonumber(months) or 0) or nil
        end
    end
    local outstanding = {}
    if mdt.can(a, 'sentences.view', nil, { silent = true }) then
        local rows = MySQL.query.await("SELECT id,fine,fine_status,title FROM blue_mdt_people_sentences WHERE citizenid=? AND expunged_at IS NULL AND fine_status IN ('outstanding','charging','pending_review') ORDER BY created_at DESC LIMIT 100", { row.citizenid }) or {}
        outstanding = mdt.filter(a, 'sentences.view', 'sentence', rows)
    end
    -- Defaulted loans from blue_loans, when it runs: lender and amount still owed.
    local loans = {}
    if GetResourceState('blue_loans') == 'started' then
        local ok, list = pcall(function() return exports.blue_loans:GetDefaults(row.citizenid) end)
        if ok and type(list) == 'table' then loans = list end
    end
    local alerts = overview.alerts(a, row.citizenid)
    local photo = MySQL.scalar.await('SELECT photo FROM blue_mdt_people_profiles WHERE citizenid=?', { row.citizenid })
    local env = mdt.records.envelope('person', row.citizenid)
    if not allowed(a, 'people.view', 'person', row.citizenid) then return nil, 'no_permission' end
    local silent = { silent = true }
    return { citizenid = row.citizenid, name = name(row), dob = info.birthdate,
        gender = info.gender == 0 and 'Male' or info.gender == 1 and 'Female' or 'Unspecified', phone = info.phone, phone_source = phoneSource, alerts = alerts, outstanding = outstanding, loans = loans,
        fingerprint = allowed(a, 'people.fingerprints', 'person', row.citizenid) and metadata.fingerprint or nil, job = job.label or job.name,
        licenses = allowed(a, 'people.licenses_view', 'person', row.citizenid) and (metadata.licences or {}) or {}, editable_licenses = config.licenses,
        photo = photo, tags = env and env.tags or {}, visibility = env and env.visibility,
        custody = custody and allowed(a, 'people.custody', 'person', row.citizenid) and custody or nil,
        can = { fingerprints = allowed(a, 'people.fingerprints', 'person', row.citizenid, true), licensesView = allowed(a, 'people.licenses_view', 'person', row.citizenid, true),
            vehicles = allowed(a, 'people.vehicles', 'person', row.citizenid, true),
            properties = allowed(a, 'people.properties', 'person', row.citizenid, true),
            edit = allowed(a, 'people.edit', 'person', row.citizenid, true),
            licenses = allowed(a, 'people.licenses', 'person', row.citizenid, true) and allowed(a, 'people.edit', 'person', row.citizenid, true),
            access = allowed(a, 'people.access', 'person', row.citizenid, true),
            warrant = mayCreate(a, 'warrants.create', silent),
            askWarrant = mayCreate(a, 'warrants.request', silent),
            sentence = mayCreate(a, 'sentences.create', silent),
            reduce = mayCreate(a, 'sentences.reduce', silent) } }
end)
mdt.callback('people.photo', { perm = 'people.edit' }, function(a, data)
    local row, err = person(a, data.id, 'people.edit')
    if not row then return nil, err end
    local photo = data.photo == '' and '' or v.imageUrl(data.photo)
    if not photo then return nil, 'bad_request' end
    local ok, why = mdt.records.update(a, 'person', row.citizenid, {
        { query = 'INSERT INTO blue_mdt_people_profiles (citizenid,photo) VALUES (?,?) ON DUPLICATE KEY UPDATE photo=VALUES(photo)', values = { row.citizenid, photo } },
    })
    if not ok then return nil, why end
    changed(a, 'person', row.citizenid, { citizenid = row.citizenid, photo = photo })
    return true
end)
-- Use qbx metadata exports for online and offline citizens; never write players directly.
mdt.callback('people.license', { perm = 'people.licenses' }, function(a, data)
    local row, err = person(a, data.id, 'people.licenses')
    if not row then return nil, err end
    local license = v.enum(data.license, config.licenses)
    if not license or type(data.enabled) ~= 'boolean' then return nil, 'bad_request' end
    if GetResourceState('qbx_core') ~= 'started' then return nil, 'core_unavailable' end
    local ok = pcall(function() return exports.qbx_core:GetPlayerByCitizenId(row.citizenid) end)
    if not ok then return nil, 'core_unavailable' end
    if not allowed(a, 'people.licenses', 'person', row.citizenid) or not allowed(a, 'people.edit', 'person', row.citizenid) then return nil, 'no_permission' end
    local saved, why = mdt.records.update(a, 'person', row.citizenid, {
        { query = 'INSERT IGNORE INTO blue_mdt_people_profiles (citizenid) VALUES (?)', values = { row.citizenid } },
    })
    if not saved then return nil, why end
    if not allowed(a, 'people.licenses', 'person', row.citizenid) or not allowed(a, 'people.edit', 'person', row.citizenid) then return nil, 'no_permission' end
    local applied = pcall(function()
        if GetResourceState('qbx_core') ~= 'started' then error('core_unavailable') end
        local live = exports.qbx_core:GetPlayerByCitizenId(row.citizenid)
        if live and live.PlayerData.citizenid ~= row.citizenid then error('person_offline') end
        local licenses = {}
        for key, value in pairs((live and live.PlayerData.metadata or v.json(row.metadata, {})).licences or {}) do licenses[key] = value end
        licenses[license] = data.enabled
        exports.qbx_core:SetMetadata(row.citizenid, 'licences', licenses)
    end)
    changed(a, 'person', row.citizenid, { citizenid = row.citizenid, license = license, enabled = data.enabled, applied = applied })
    if not applied then return nil, 'core_unavailable' end
    return true
end)
mdt.callback('people.vehicles', { perm = 'people.vehicles', read = true }, function(a, data)
    local row, err = person(a, data.id, 'people.vehicles')
    if not row then return nil, err end
    if GetResourceState('blue_vin') ~= 'started' then return nil, 'vin_unavailable' end
    local page = v.page(data, 10)
    -- Registry pagination precedes MDT visibility. Count visible cars in VIN
    -- order across provider batches, keeping only the requested window.
    local rows, visible, scanned, expected = {}, 0, 0, nil
    for batch = 1, 10000 do -- blue_vin caps SearchRecords at page 10000, 100 cars per request.
        local ok, result = pcall(function()
            return exports.blue_vin:SearchRecords({ citizenid = row.citizenid, page = batch, limit = 100 })
        end)
        if not allowed(a, 'people.vehicles', 'person', row.citizenid) then return nil, 'no_permission' end
        if not ok or type(result) ~= 'table' or type(result.records) ~= 'table' then return nil, 'vin_unavailable' end
        local total = v.int(result.total, 0) or #result.records
        if expected and total ~= expected then return nil, 'stale' end
        expected = total
        local ids, cars = {}, {}
        for _, car in ipairs(result.records) do
            if type(car) == 'table' and type(car.vin) == 'string' and #car.vin == 17 and car.vin:match('^%w+$')
                and (not car.scratched or car.scratched == 0) and car.status ~= 'scratched' and car.status ~= 'scrapped'
                and (not car.citizenid or car.citizenid == row.citizenid) then
                ids[#ids + 1], cars[#cars + 1] = 'v:' .. car.vin, car
            end
        end
        -- A registration may not yet have an MDT file.
        local records, why = mdt.records.envelopes('vehicle', ids)
        if why or GetResourceState('blue_vin') ~= 'started' then return nil, 'vin_unavailable' end
        for i, car in ipairs(cars) do
            local record = records[ids[i]]
            local inPage = visible >= page.offset and #rows < page.perPage
            if not record or mdt.can(a, 'vehicle.view', record, { silent = true, nowatch = not inPage }) then
                visible = visible + 1
                if inPage then rows[#rows + 1] = { vin = car.vin, plate = car.plate, model = car.model, status = car.status } end
            end
        end
        scanned = scanned + #result.records
        if scanned == total then break end
        if scanned > total or #result.records == 0 or batch == 10000 then return nil, 'vin_unavailable' end
    end
    if not allowed(a, 'people.vehicles', 'person', row.citizenid) then return nil, 'no_permission' end
    return v.pageResult(rows, visible, page)
end)
mdt.callback('people.properties', { perm = 'people.properties', read = true }, function(a, data)
    local row, err = person(a, data.id, 'people.properties')
    if not row then return nil, err end
    if GetResourceState('qbx_properties') ~= 'started' then return nil, 'properties_unavailable' end
    local page = v.page(data, 10)
    local ok, rows, total = pcall(function()
        local count = MySQL.scalar.await('SELECT COUNT(*) FROM properties WHERE owner=?', { row.citizenid }) or 0
        return MySQL.query.await('SELECT id,property_name,keyholders FROM properties WHERE owner=? ORDER BY id LIMIT ? OFFSET ?', { row.citizenid, page.perPage, page.offset }), count
    end)
    if not ok then return nil, 'properties_unavailable' end
    -- Key holders the viewer may not see as people are counted, never named (polish-1 masking rule).
    local holders, ids, seen = {}, {}, {}
    for _, property in ipairs(rows or {}) do
        property.holders = {}
        for _, cid in ipairs(v.json(property.keyholders, {})) do
            cid = v.citizenid(cid)
            if cid then
                property.holders[#property.holders + 1] = cid
                if not seen[cid] then seen[cid], ids[#ids + 1] = true, cid end
            end
        end
        property.keyholders = nil
    end
    if #ids > 0 then
        for _, p in ipairs(MySQL.query.await('SELECT citizenid,charinfo FROM players WHERE citizenid IN (?)', { ids }) or {}) do holders[p.citizenid] = name(p) end
    end
    local envelopes = #ids > 0 and mdt.records.envelopes('person', ids) or {}
    if not allowed(a, 'people.properties', 'person', row.citizenid) then return nil, 'no_permission' end
    for _, property in ipairs(rows or {}) do
        local named, hidden = {}, 0
        for _, cid in ipairs(property.holders) do
            local env = envelopes[cid]
            if env and holders[cid] and mdt.can(a, 'people.view', env, { silent = true }) then named[#named + 1] = { citizenid = cid, name = holders[cid] }
            else hidden = hidden + 1 end
        end
        property.holders, property.hiddenHolders = named, hidden
    end
    return v.pageResult(rows or {}, total, page)
end)

local function penalCode()
    local loaded = false
    for key, module in pairs(mdt.modules or {}) do
        if key == 'legislation' or module == 'legislation' or type(module) == 'table' and module.name == 'legislation' then loaded = true end
    end
    if not loaded then return nil, 'penal_code_unavailable' end
    return true
end
mdt.callback('people.charges', { perm = 'people.view', read = true }, function(a, data)
    if not penalCode() then return nil, 'penal_code_unavailable' end
    local page = v.page(data, 25)
    local q = v.like(v.text(data.query, 64, true) or '')
    local ok, rows, count = pcall(function()
        local base = ' FROM blue_mdt_legislation_charges WHERE effective_at<=NOW() AND (repealed_at IS NULL OR repealed_at>NOW()) AND (code LIKE ? OR title LIKE ?)'
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, { q, q }) or 0
        return MySQL.query.await('SELECT id,code,title,class,fine,jail_months,points' .. base .. ' ORDER BY code LIMIT ? OFFSET ?', { q,q,page.perPage,page.offset }), total
    end)
    if not mdt.can(a, 'people.view') then return nil, 'no_permission' end
    if not ok then return nil, 'penal_code_unavailable' end
    return v.pageResult(rows or {}, count, page)
end)
-- `raw`: penal code ids, or { id, count }. A report brings its own.
local function charges(raw, link)
    if link then raw = link.source.ids end
    if not penalCode() then return nil, 'penal_code_unavailable' end
    if type(raw) ~= 'table' or #raw < 1 or #raw > 30 then return nil, 'bad_request' end
    local ids, counts = {}, {}
    for _, entry in ipairs(raw) do
        local id, count = entry, 1
        if type(entry) == 'table' then id, count = entry.id, v.int(entry.count, 1, 99) end
        id = v.id(id)
        if not id or not count or counts[id] then return nil, 'bad_request' end
        counts[id], ids[#ids + 1] = count, id
    end
    if link then counts = link.source.counts end
    local ok, rows = pcall(MySQL.query.await, [[SELECT id,code,title,class,fine,jail_months,points FROM blue_mdt_legislation_charges
        WHERE id IN (?) AND effective_at<=NOW() AND (repealed_at IS NULL OR repealed_at>NOW()) ORDER BY code]], { ids })
    if not ok then return nil, 'penal_code_unavailable' end
    if not rows or #rows ~= #ids then return nil, 'charge_unavailable' end
    local fine, jail, points = 0, 0, 0
    for _, c in ipairs(rows) do
        if not v.int(c.fine, 0, 10000000) or not v.int(c.jail_months, 0, 100000) or not v.int(c.points, 0, 10000) then return nil, 'charge_unavailable' end
        local count = counts[c.id]
        if not count then return nil, 'charge_unavailable' end
        c.count = count
        if link then
            for _, line in ipairs(link.source.rows) do
                if line.chargeId == c.id and (line.fine ~= c.fine or line.jail ~= c.jail_months or line.points ~= c.points) then
                    return nil, 'charge_unavailable'
                end
            end
        end
        fine, jail, points = fine + c.fine*count, jail + c.jail_months*count, points + c.points*count
        if fine > 2147483647 or points > 2147483647 or jail > 99999 then return nil, 'bad_request' end
    end
    return rows, fine, jail, points
end
local function uuid() return MySQL.scalar.await('SELECT UUID()') end
local function columns(kind, alias)
    local p = alias and alias .. '.' or ''
    local out = p .. 'id,' .. p .. 'citizenid,' .. p .. 'title,' .. p .. 'charges,UNIX_TIMESTAMP(' .. p .. 'created_at) AS created_at'
    if kind == 'warrant' then
        return out .. ',' .. p .. 'scope,' .. p .. 'hours,' .. p .. 'asked_name,' .. p .. 'status,UNIX_TIMESTAMP(' .. p .. 'expires_at) AS expires_at,UNIX_TIMESTAMP(' .. p .. "resolved_at) AS resolved_at,IF(" .. p .. "status='open' AND " .. p .. "expires_at<=NOW(),'expired'," .. p .. 'status) AS display_status'
    end
    return out .. ',' .. p .. 'fine,' .. p .. 'jail_months,' .. p .. 'points,' .. p .. 'reduction,' .. p .. 'fine_status,' .. p .. 'jail_status,' .. p .. 'destination_status,' .. p .. 'destination'
end
local warrantRights = require('modules.people.warrants')(mdt, { person = person, charges = charges, changed = changed, mayCreate = mayCreate, uuid = uuid })
mdt.callback('people.sentenceOptions', { perm = 'people.view', read = true }, function(a, data)
    return require('modules.people.booking').sentenceOptions(a, data, mayCreate)
end)
-- What the list can be narrowed to. Expiry is a matter of time, not a stored step.
local STATUS <const> = {
    open = "d.status='open' AND d.expires_at>NOW()", expired = "(d.status='expired' OR d.status='open' AND d.expires_at<=NOW())",
    requested = "d.status='requested'", denied = "d.status='denied'", served = "d.status='served'", closed = "d.status IN ('closed','withdrawn')",
}

mdt.callback('people.records', { perm = 'people.view', read = true }, function(a, data)
    local kind = v.enum(data.kind, tables)
    if not kind then return nil, 'bad_request' end
    local subject
    if data.person then
        local err
        subject, err = person(a, data.person)
        if not subject then return nil, err end
    end
    local page = v.page(data, 15)
    local policy, params = mdt.sqlFilter(a, perms[kind] .. '.view', kind, 'r')
    local base = ' FROM ' .. tables[kind] .. " d JOIN blue_mdt_records r ON r.record_type=? AND r.record_id=d.id WHERE " .. policy
    if kind == 'sentence' then base = base .. ' AND d.expunged_at IS NULL' end
    params = append({ kind }, params)
    if subject then base = base .. ' AND d.citizenid=?'; params[#params + 1] = subject.citizenid end
    local status = kind == 'warrant' and v.enum(data.status, STATUS)
    if status then base = base .. ' AND ' .. STATUS[status] end
    local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
    -- Prioritise actionable warrants across the whole citizen history before taking a page.
    local order = 'd.created_at DESC, d.id DESC'
    if subject and kind == 'warrant' then order = '(' .. STATUS.open .. ') DESC, ' .. order end
    local rows = MySQL.query.await('SELECT ' .. columns(kind, 'd') .. base .. ' ORDER BY ' .. order .. ' LIMIT ? OFFSET ?', append({ table.unpack(params) }, { page.perPage,page.offset })) or {}
    local subjectIds = {}
    for _, row in ipairs(rows) do subjectIds[#subjectIds + 1] = row.citizenid end
    local subjectEnvelopes = mdt.records.envelopes('person', subjectIds)
    local out = {}
    for _, row in ipairs(mdt.filter(a, perms[kind] .. '.view', kind, rows)) do
        do
            local env = subjectEnvelopes[row.citizenid]
            if not env or not mdt.can(a, 'people.view', env, { silent = true }) then row.citizenid = nil end
            row.charges = v.json(row.charges, {})
            out[#out + 1] = row
        end
    end
    if subject and not allowed(a, 'people.view', 'person', subject.citizenid) then return nil, 'no_permission' end
    local result = v.pageResult(out, total, page)
    if kind == 'sentence' and subject then result.canReview = orders.canReview(a, subject.citizenid) end
    return result
end)
mdt.callback('people.record', { custom = true, read = true, reason = 'Checks the requested warrant or sentence envelope after every read.' }, function(a, data)
    local kind, id = v.enum(data.kind, tables), v.id(data.id)
    if not kind or not id then return nil, 'bad_request' end
    if not allowed(a, perms[kind] .. '.view', kind, id) then return nil, 'no_permission' end
    local details = kind == 'sentence' and ',outcome,expunge_version' or ''
    local active = kind == 'sentence' and ' AND expunged_at IS NULL' or ''
    local row = MySQL.single.await('SELECT ' .. columns(kind) .. details .. ' FROM ' .. tables[kind] .. ' WHERE id=?' .. active, { id })
    local env = mdt.records.envelope(kind, id)
    if not row then return nil, 'not_found' end
    if not allowed(a, perms[kind] .. '.view', kind, id) then return nil, 'no_permission' end
    row.charges, row.tags, row.visibility = v.json(row.charges, {}), env and env.tags or {}, env and env.visibility
    if kind == 'warrant' then
        local more = MySQL.single.await([[SELECT status,request_actor,source_report,report_id,reason,decided_name,decided_note,
            UNIX_TIMESTAMP(decided_at) AS decided_at FROM blue_mdt_people_warrants WHERE id=?]], { id })
        if not more then return nil, 'not_found' end
        row.reason, row.decided_name, row.decided_note, row.decided_at = more.reason, more.decided_name, more.decided_note, more.decided_at
        row.mine = more.request_actor == a.citizenid
        if more.source_report and mdt.can(a, 'reports.view', { type = 'report', id = more.source_report }, { silent = true }) then row.report = more.source_report end
        if more.status == 'served' and not row.scope and more.report_id
            and allowed(a, 'people.view', 'person', row.citizenid, true) and allowed(a, 'reports.view', 'report', more.report_id, true) then
            row.arrestReport = more.report_id
        end
        more.id, more.citizenid, more.scope = id, row.citizenid, row.scope
        row.can = warrantRights(a, more)
    else
        row.outcome = v.json(row.outcome, nil)
        row.canExpunge = orders.canExpunge(a, row)
        if row.canExpunge then
            local _, blocked = orders.settled(row)
            row.expungeBlocked = blocked
        else
            row.expunge_version = nil
        end
    end
    row.canEdit = allowed(a, perms[kind] .. '.edit', kind, id, true)
    row.canCollect = kind == 'sentence' and allowed(a, 'sentences.collect', kind, id, true)
    row.canJail = kind == 'sentence' and allowed(a, 'sentences.jail', kind, id, true)
    if not allowed(a, 'people.view', 'person', row.citizenid, true) then row.citizenid = nil end
    row.canAccess = allowed(a, perms[kind] .. '.access', kind, id, true)
    if not allowed(a, perms[kind] .. '.view', kind, id, true) then return nil, 'no_permission' end
    return row
end)

-- Reserved value outside the business job alphabet. An empty destination removes the fine.
local cityDestination <const> = '@city'
require('modules.people.sentencing')(mdt, { person = person, charges = charges, changed = changed,
    mayCreate = mayCreate, uuid = uuid, cityDestination = cityDestination })
mdt.stats.provide('warrants.open', function(a)
    local policy, params = mdt.sqlFilter(a, 'warrants.view', 'warrant', 'r')
    return { value = MySQL.scalar.await("SELECT COUNT(*) FROM blue_mdt_people_warrants w JOIN blue_mdt_records r ON r.record_type='warrant' AND r.record_id=w.id WHERE w.status='open' AND w.expires_at>NOW() AND " .. policy, params) or 0, hint = 'Unserved, unexpired warrants' }
end, 'warrants.view')

-- Settings are domain data; a fixed singleton prevents clients selecting another record.
mdt.callback('people.settings', { perm = 'people.manage', read = true }, function(a)
    local destination = MySQL.scalar.await("SELECT destination FROM blue_mdt_people_settings WHERE id='fines'") or ''
    if not mdt.can(a, 'people.manage', mdt.records.envelope('people_settings', 'fines') and { type = 'people_settings', id = 'fines' } or nil) then return nil, 'no_permission' end
    return { destination = destination }
end)
mdt.callback('people.saveSettings', { perm = 'people.manage' }, function(a, data)
    local destination = data.destination == '' and '' or v.text(data.destination, 64)
    if not destination or destination ~= '' and destination ~= cityDestination and not destination:match('^[%w_]+$') then return nil, 'bad_request' end
    if not a.superadmin and not mdt.access.isSteward('person', a.primary) then return nil, 'no_permission' end
    return require('server.core.serial')('people:settings', function()
        if not mdt.can(a, 'people.manage', mdt.records.envelope('people_settings', 'fines') and { type = 'people_settings', id = 'fines' } or nil) then return nil, 'no_permission' end
        if destination == cityDestination then
            if GetResourceState('blue_city') ~= 'started' then return nil, 'city_unavailable' end
        elseif destination ~= '' then
            if GetResourceState('blue_business') ~= 'started' then return nil, 'business_unavailable' end
            local ok, permitted = pcall(function() return exports.blue_business:Can(a.source, destination, 'bank.deposit') end)
            if not ok or not permitted then return nil, 'no_permission' end
        end
        if not mdt.can(a, 'people.manage', mdt.records.envelope('people_settings', 'fines') and { type = 'people_settings', id = 'fines' } or nil) then return nil, 'no_permission' end
        local statements = { { query = "INSERT INTO blue_mdt_people_settings (id,destination) VALUES ('fines',?) ON DUPLICATE KEY UPDATE destination=VALUES(destination)", values = { destination } } }
        -- Checked singleton additionally requires people_settings.create/edit (foundation mutation contract).
        local env = mdt.records.envelope('people_settings', 'fines')
        local ok, err
        if env then ok, err = mdt.records.update(a, 'people_settings', 'fines', statements)
        else ok, err = mdt.records.create(a, 'people_settings', 'fines', statements) end
        if not ok then return nil, err end
        mdt.revisions.save(a, 'people_settings', 'fines', { destination = destination }, { summary = 'Fine destination changed' })
        mdt.audit.log(a, { action = 'people.settings', record = {type='people_settings',id='fines'}, details = { destination = destination } })
        return true
    end)
end)
