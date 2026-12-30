-- Incident reports: fields, people with roles, charges per suspect (copied from the penal code), the
-- owner department's workflow and the list. The body is the live document 'report.body'.
local mdt = require 'server.mdt'
local common = require 'modules.records.common'

local validate = mdt.validate
local dispatch = require 'modules.records.dispatch'
local serial = require 'server.core.serial'

local KINDS <const> = { incident = true, arrest = true, traffic = true, use_of_force = true, investigation = true, other = true }
local STATUSES <const> = { draft = true, published = true, submitted = true, approved = true, returned = true }
local STAGE_FROM <const> = { draft = 'published', published = 'draft' }
local ROLES <const> = { suspect = true, victim = true, witness = true, officer = true }
local CREATE_VISIBILITY <const> = { internal = true, restricted = true, sealed = true }
-- Review steps, all behind reports.approve (the `approve` action, not reports.edit). Only `approve` is barred
-- to the author; return and reopen never produce an approval, so separation of duties does not apply to them.
local DECISIONS <const> = {
    approve = { from = 'submitted', to = 'approved', label = 'Approved', verb = 'approved' },
    ['return'] = { from = 'submitted', to = 'returned', label = 'Returned', verb = 'returned' },
    reopen = { from = 'approved', to = 'draft', label = 'Reopened', verb = 'reopened' },
}
local MAX_PEOPLE <const> = 40
local MAX_CHARGES <const> = 60

---@param id string
local function target(id) return { type = 'report', id = id } end

---@param id string
---@return table?
local function load(id)
    return MySQL.single.await([[SELECT id, number, title, kind, status, location, author, author_name AS authorName,
        dispatch_id AS callId, dispatch_code AS callCode, vehicle_plate AS vehiclePlate, vehicle_model AS vehicleModel,
        vehicle_record AS vehicleRecord, list_version AS listVersion,
        UNIX_TIMESTAMP(occurred_at) AS occurred, UNIX_TIMESTAMP(submitted_at) AS submitted, reviewed_by AS reviewedBy,
        reviewed_by_name AS reviewedByName, UNIX_TIMESTAMP(reviewed_at) AS reviewed, review_note AS reviewNote,
        UNIX_TIMESTAMP(created_at) AS created, UNIX_TIMESTAMP(updated_at) AS updated
        FROM blue_mdt_reports WHERE id = ?]], { id })
end

---@param row table
---@return table
local function fields(row)
    return { title = row.title, kind = row.kind, location = row.location or '', occurred = row.occurred or 0, status = row.status }
end

---Content edit rights, checked early: the report is open (common.reportContent) and the actor holds reports.edit.
---@param a MdtActor
---@param row table
---@param options table?
---@return boolean ok
---@return string? error
local function editable(a, row, options)
    if not common.reportOpen(row.status, row.direct) then return false, 'report_locked' end
    return mdt.can(a, 'reports.edit', target(row.id), options)
end

local function deletable(row)
    if row.direct then return row.status == 'draft' end
    return row.status ~= 'approved'
end

local function linkedWarrant(id)
    return mdt.loaded('people') and MySQL.scalar.await('SELECT 1 FROM blue_mdt_people_warrants WHERE report_id = ? LIMIT 1', { id })
end

-- Both editors submit complete lists. Removing a suspect also removes their
-- charges, so they must share one revision inside the report lock.
local function bumpLists(id)
    return { query = 'UPDATE blue_mdt_reports SET list_version = list_version + 1 WHERE id = ?', values = { id } }
end

---The checked update of report content. After the last preparatory await, under the record lock, it rereads
---the status through the one content guard and runs `extra` (secondary permissions on the live actor); the
---core then rechecks reports.edit, deny and seal before the transaction.
---@param a MdtActor
---@param id string
---@param statements table[]
---@param extra (fun(a: MdtActor): boolean, string?)?
local function saveContent(a, id, statements, extra, category)
    return mdt.records.update(a, 'report', id, statements, { category = category, check = function(live, env)
        local ok, why = common.reportContent(id, env)
        if ok and extra then ok, why = extra(live) end
        return ok, why
    end })
end

---Every transition checks the live owner workflow and expected stage under the same lock as edits.
---The core then validates the live actor's edit (or review) rights, category, ACL and seal.
local function saveStatus(a, row, statement, decision)
    return mdt.records.update(a, 'report', row.id, { statement }, {
        action = decision and 'approve' or nil,
        check = function(live, env)
            local status, direct = common.liveReport(row.id, env)
            if direct ~= row.direct or status ~= row.status then return false, 'bad_status' end
            if decision and decision.to == 'approved' and row.author == live.citizenid then return false, 'own_report' end
            return true
        end,
    })
end

---Reads the report for a write, holding its record lock (the one checked mutations and docs.lock take).
---@param a MdtActor
---@param data table
---@param fn fun(row: table): any, string?
local function write(a, data, fn)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    return mdt.records.lock('report', id, function()
        local row = load(id)
        if not row then return nil, 'not_found' end
        local env, err = mdt.records.envelope('report', id)
        if not env then return nil, err or 'not_found' end
        row.status, row.direct = common.reportState(row.status, env.department)
        return fn(row)
    end)
end

---@param id string
---@return table[]
local function peopleOf(id)
    return MySQL.query.await('SELECT citizenid, role FROM blue_mdt_reports_people WHERE report_id = ? ORDER BY role, sort', { id }) or {}
end

---@param list table[]
---@return string[]
local function peopleKeys(list)
    local out = {}
    for i, p in ipairs(list) do out[i] = ('%s:%s'):format(p.role, p.citizenid) end
    table.sort(out)
    return out
end

-- Add responders only to the shared internal draft. Keep former responders,
-- manually entered roles, charges and the author's narrative intact.
local function syncResponders(a, id, call)
    if not dispatch.shared or #call.units == 0 then return end
    return mdt.records.lock('report', id, function()
        local env = mdt.records.envelope('report', id)
        if not env or env.visibility ~= 'internal' or mdt.access.guarded(env)
            or not mdt.can(a, 'reports.edit', env, { silent = true }) then return end
        local row = load(id)
        if not row or row.callId ~= call.id or row.status ~= 'draft' then return end
        local people, seen, statements, added = peopleOf(id), {}, {}, {}
        for _, person in ipairs(people) do
            if person.role == 'officer' then seen[person.citizenid] = true end
        end
        local before = peopleKeys(people)
        for _, officer in ipairs(call.units) do
            if #people >= MAX_PEOPLE then break end
            if not seen[officer.id] then
                seen[officer.id], added[officer.id] = true, true
                people[#people + 1] = { citizenid = officer.id, role = 'officer' }
                statements[#statements + 1] = {
                    query = "INSERT INTO blue_mdt_reports_people (report_id, citizenid, role, sort) VALUES (?, ?, 'officer', ?)",
                    values = { id, officer.id, #people },
                }
            end
        end
        if #statements == 0 or dispatch.first(call.id) ~= id then return end
        statements[#statements + 1] = bumpLists(id)
        local saved = saveContent(a, id, statements, function(live)
            local latest, why = dispatch.read(live, call.id, true)
            if not latest then return false, why end
            local current = mdt.records.envelope('report', id)
            if not current or mdt.access.guarded(current) or not mdt.can(live, 'reports.view', current) then
                return false, 'restricted'
            end
            local visible = {}
            for _, officer in ipairs(latest.units) do visible[officer.id] = true end
            for cid in pairs(added) do
                if not visible[cid] then return false, 'stale' end
            end
            return true
        end)
        if not saved then return end
        common.history(a, 'report', id, 'reports.edit', { people = before }, { people = peopleKeys(people) }, 'Dispatch responders added')
        common.changed('report', id, 'reports.view')
        return true
    end)
end

-- The report identifies the call. The client cannot ask for a different call's
-- timeline or supply responders. A refresh can append officers, so it is a write.
mdt.callback('records.reports.dispatch', { perm = 'reports.view' }, function(a, data)
    if not dispatch.allowed('reports') or not (dispatch.shared or dispatch.allowed('syncUpdates')) then return nil, 'dispatch_disabled' end
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    if not mdt.can(a, 'reports.view', target(id)) then return nil, 'restricted' end
    local row = load(id)
    if not row or not row.callId then return nil, 'not_found' end
    local call, err = dispatch.read(a, row.callId, true)
    if not call then return nil, err end
    if row.status == 'draft' then syncResponders(a, id, call) end
    if not dispatch.allowed('syncUpdates') then return { disabled = true, closed = call.closed } end
    local result, why = dispatch.updates(a, call.id)
    if not result then return nil, why end
    if not mdt.current(a) or not mdt.can(a, 'reports.view', target(id)) then return nil, 'restricted' end
    return result
end)

-- Only the VIN provider can identify a registration. Never substitute a plate
-- search or a client-supplied vehicle when the provider is missing.
local function registration(vin)
    if GetResourceState('blue_vin') ~= 'started' then return end
    local ok, record = pcall(function() return exports.blue_vin:GetRecord(vin) end)
    if not ok or type(record) ~= 'table' or record.scratched or record.status == 'scratched'
        or record.status == 'scrapped' or GetResourceState('blue_vin') ~= 'started' then return end
    if record.vin ~= nil and record.vin ~= vin then return end
    return validate.text(record.plate, 12), validate.text(record.model, 64, true)
end

mdt.callback('records.reports.list', { read = true, perm = 'reports.view' }, function(a, data)
    local page = validate.page(data, 25)
    local query = validate.text(data.query, 64, true) or ''
    local status = validate.enum(data.status, STATUSES)
    local kind = validate.enum(data.kind, KINDS)
    local person = data.person ~= nil and validate.citizenid(data.person) or nil
    if data.person ~= nil and not person then return nil, 'bad_request' end
    local vehicles = mdt.can(a, 'vehicle.view', nil, { silent = true })

    local where, params = { '1 = 1' }, {}
    if data.tag ~= nil then
        local id = validate.int(data.tag, 1)
        if not id or not mdt.tags.get(id) or not mdt.can(a, 'tags.view', { type = 'tag', id = tostring(id) }, { silent = true }) then
            return nil, 'no_permission'
        end
        where[#where + 1] = "EXISTS (SELECT 1 FROM blue_mdt_record_tags t WHERE t.record_type = 'report' AND t.record_id = x.id AND t.tag_id = ?)"
        params[#params + 1] = id
    end
    if query ~= '' then
        local like = validate.like(query)
        -- Search the plate recorded at the incident, even if the officer later renamed the report.
        where[#where + 1] = vehicles and '(x.title LIKE ? OR x.location LIKE ? OR x.number = ? OR x.vehicle_plate LIKE ?)'
            or '(x.title LIKE ? OR x.location LIKE ? OR x.number = ?)'
        params[#params + 1], params[#params + 2], params[#params + 3] = like, like, validate.int(query:match('^#?(%d+)$'), 1) or 0
        if vehicles then params[#params + 1] = like end
    end
    local reviewable = validate.bool(data.reviewable)
    if reviewable then
        local policy, values = common.reviewable(a)
        where[#where + 1] = policy
        for _, value in ipairs(values) do params[#params + 1] = value end
    end
    if status then where[#where + 1] = common.reportStatusSQL .. ' = ?'; params[#params + 1] = status end
    if kind then where[#where + 1] = 'x.kind = ?'; params[#params + 1] = kind end
    if validate.bool(data.week) then where[#where + 1] = 'x.created_at >= NOW() - INTERVAL 7 DAY' end
    if validate.bool(data.mine) then
        where[#where + 1] = "(x.author = ? OR EXISTS (SELECT 1 FROM blue_mdt_reports_people p WHERE p.report_id = x.id AND p.citizenid = ? AND p.role = 'officer'))"
        params[#params + 1], params[#params + 2] = a.citizenid, a.citizenid
    end
    if person then
        where[#where + 1] = 'EXISTS (SELECT 1 FROM blue_mdt_reports_people p WHERE p.report_id = x.id AND p.citizenid = ?)'
        params[#params + 1] = person
    end

    local rows, total = common.page(a, {
        table = 'blue_mdt_reports', type = 'report', perm = 'reports.view', page = page,
        select = [[x.id, x.number, x.title, x.kind, x.status, x.location, x.vehicle_plate AS vehiclePlate, x.author_name AS authorName,
            UNIX_TIMESTAMP(x.created_at) AS created, UNIX_TIMESTAMP(x.updated_at) AS updated]],
        where = table.concat(where, ' AND '), params = params, order = 'x.created_at DESC, x.number DESC',
    })

    if reviewable then
        rows = mdt.filter(a, 'reports.approve', 'report', rows)
    end

    -- Suspects of the page's reports in one query (chips resolve their names per viewer).
    if #rows > 0 then
        local ids, byId = {}, {}
        for i, row in ipairs(rows) do ids[i] = row.id; byId[row.id] = row; row.suspects = {} end
        for _, p in ipairs(MySQL.query.await("SELECT report_id, citizenid FROM blue_mdt_reports_people WHERE report_id IN (?) AND role = 'suspect' ORDER BY sort", { ids }) or {}) do
            local list = byId[p.report_id] and byId[p.report_id].suspects
            if list and #list < 4 then list[#list + 1] = p.citizenid end
        end
    end

    if not vehicles or not mdt.can(a, 'vehicle.view', nil, { silent = true }) then
        for _, row in ipairs(rows) do row.vehiclePlate = nil end
    end
    return validate.pageResult(rows, total, page)
end)

mdt.callback('records.reports.get', { read = true, perm = 'reports.view' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local ok, why = mdt.can(a, 'reports.view', target(id))
    if not ok then return nil, why end

    local row = load(id)
    if not row then return nil, 'not_found' end
    row.people = peopleOf(id)
    if mdt.loaded('people') then row.bookings = require('modules.people.booking').summary(a, id) end
    row.charges = MySQL.query.await([[SELECT id, citizenid, charge_id AS chargeId, code, title, class, fine, jail_months AS jail, points, count
        FROM blue_mdt_reports_charges WHERE report_id = ? ORDER BY id]], { id }) or {}
    row.evidence = common.visible(a, 'evidence.view', 'evidence', MySQL.query.await([[SELECT e.id, e.number, e.title, e.kind, e.status
        FROM blue_mdt_evidence_links l JOIN blue_mdt_evidence e ON e.id = l.evidence_id
        WHERE l.record_type = 'report' AND l.record_id = ? ORDER BY e.number LIMIT 100]], { id }) or {})
    row.cases = common.visible(a, 'cases.view', 'case', MySQL.query.await([[SELECT c.id, c.number, c.title, c.status
        FROM blue_mdt_cases_reports l JOIN blue_mdt_cases c ON c.id = l.case_id WHERE l.report_id = ? ORDER BY c.number LIMIT 50]], { id }) or {})

    local hasWarrant = deletable(row) and linkedWarrant(id)
    -- A known but unreadable registration must never turn into a plate lookup.
    if not mdt.can(a, 'vehicle.view', nil, { silent = true }) then
        row.vehiclePlate, row.vehicleModel, row.vehicleRecord = nil, nil, nil
    elseif row.vehicleRecord then
        local vin = row.vehicleRecord:match('^v:(%w+)$')
        if not vin or not registration(vin) or not mdt.can(a, 'vehicle.view', { type = 'vehicle', id = row.vehicleRecord }, { silent = true }) then
            row.vehicleRecord, row.vehicleWithheld = nil, true
        end
    end
    -- The queries awaited: the report may have been sealed meanwhile.
    local env = mdt.records.envelope('report', id)
    if not env or not mdt.can(a, 'reports.view', env, { silent = true }) then return nil, 'restricted' end

    local silent = { silent = true }
    row.status, row.direct = common.reportState(row.status, env.department)
    local canEdit = common.reportOpen(row.status, row.direct) and (mdt.can(a, 'reports.edit', env, silent))
    local approver = not row.direct and (mdt.can(a, 'reports.approve', env, silent))
    row.visibility, row.tags, row.department = env.visibility, env.tags, common.department(env.department)
    row.penalCode = common.penalCode()
    row.can = {
        edit = canEdit,
        publish = row.direct and canEdit and row.status == 'draft',
        draft = row.direct and canEdit and row.status == 'published',
        submit = not row.direct and canEdit,
        approve = approver and row.status == 'submitted' and row.author ~= a.citizenid,
        ['return'] = approver and row.status == 'submitted',
        reopen = approver and row.status == 'approved',
        delete = deletable(row) and not hasWarrant and (mdt.can(a, 'reports.delete', env, silent)),
        tags = common.canTag(a, 'reports', env),
    }
    row.author = nil
    return row
end)

local function reuseReport(a, callId)
    local existing, err = dispatch.existing(a, callId)
    if not existing then return nil, err end
    local latest, why = dispatch.read(a, callId, true)
    if not latest then return nil, why end
    syncResponders(a, existing.id, latest)
    if not mdt.current(a) or not mdt.can(a, 'reports.view', target(existing.id)) then return nil, 'restricted' end
    return existing
end

local function createReport(a, data)
    local origin
    if data.call ~= nil then
        local err
        origin, err = dispatch.named(a, data.call)
        if not origin then return nil, err end
        local existing, why = reuseReport(a, origin.id)
        if existing or why then return existing, why end
        data = { title = origin.title, location = origin.location, occurred = origin.occurred }
    end
    local title = validate.text(data.title, 160)
    if not title then return nil, 'bad_title' end
    local kind = data.kind == nil and 'incident' or validate.enum(data.kind, KINDS)
    local location = validate.text(data.location or '', 160, true)
    local occurred = (data.occurred == nil or data.occurred == 0) and 0 or common.time(data.occurred)
    local visibility = data.visibility == nil and 'internal' or validate.enum(data.visibility, CREATE_VISIBILITY)
    if not kind or not location or not occurred or not visibility then return nil, 'bad_request' end

    -- Own it in the requested department when it grants reports.create there, else the primary one.
    local granting = mdt.granting(a, 'reports.create')
    local wanted = validate.int(data.department, 1)
    local department = (wanted and common.has(granting, wanted) and wanted) or (common.has(granting, a.primary) and a.primary) or granting[1]

    local id = common.newId()
    if not id then return nil, 'id_unavailable' end

    -- A shortcut from a citizen or registered vehicle is one creation, with the source checked again
    -- under the new record lock. The client never supplies the registered plate or model.
    local sourceCall = origin or {}
    local subject, role
    if data.subject ~= nil then
        if type(data.subject) ~= 'table' then return nil, 'bad_request' end
        if not common.has(mdt.granting(a, 'reports.edit'), department) and not a.superadmin then return nil, 'no_permission' end
        if data.subject.type == 'person' then
            local cid = validate.citizenid(data.subject.id)
            role = validate.enum(data.subject.role, ROLES)
            if not cid or not role or role == 'officer' then return nil, 'bad_request' end
            subject = { type = 'person', id = cid }
            if not mdt.can(a, 'people.view', subject) then return nil, 'no_permission' end
            if not common.existing({ cid })[cid] then return nil, 'unknown_person' end
        elseif data.subject.type == 'vehicle' then
            local car = validate.id(data.subject.id)
            local vin = car and car:match('^v:(%w+)$')
            if not vin or #vin ~= 17 then return nil, 'bad_request' end
            subject = { type = 'vehicle', id = car }
            if not mdt.can(a, 'vehicle.view', subject) then return nil, 'no_permission' end
            sourceCall.plate, sourceCall.model = registration(vin)
            if not sourceCall.plate then return nil, 'not_found' end
        else return nil, 'bad_request' end
    end
    local statements = {
        { query = [[INSERT INTO blue_mdt_reports (id, title, kind, location, occurred_at, author, author_name,
            dispatch_id, dispatch_code, vehicle_plate, vehicle_model, vehicle_record, shared_dispatch_id)
            VALUES (?, ?, ?, NULLIF(?, ''), FROM_UNIXTIME(NULLIF(?, 0)), ?, ?, NULLIF(?,0), NULLIF(?,''), NULLIF(?,''), NULLIF(?,''), NULLIF(?,''), NULLIF(?,0))]],
            values = { id, title, kind, location, occurred, a.citizenid, a.name or '', sourceCall.id or 0,
                sourceCall.code or '', sourceCall.plate or '', sourceCall.model or '', subject and subject.type == 'vehicle' and subject.id or '',
                dispatch.shared and sourceCall.id or 0 } },
        { query = "INSERT INTO blue_mdt_reports_people (report_id, citizenid, role, sort) VALUES (?, ?, 'officer', 0)", values = { id, a.citizenid } },
    }
    if role then
        statements[#statements + 1] = {
            query = 'INSERT INTO blue_mdt_reports_people (report_id, citizenid, role, sort) VALUES (?, ?, ?, ?)',
            values = { id, subject.id, role, 1 },
        }
    end
    for i, officer in ipairs(sourceCall.units or {}) do
        statements[#statements + 1] = {
            query = "INSERT INTO blue_mdt_reports_people (report_id, citizenid, role, sort) VALUES (?, ?, 'officer', ?)",
            values = { id, officer.id, i },
        }
    end
    local ok, err = mdt.records.create(a, 'report', id, statements, {
        department = department, visibility = visibility, category = kind,
        check = subject and function(live)
            if not live.superadmin and not common.has(mdt.granting(live, 'reports.edit'), department) then return false, 'no_permission' end
            if not mdt.can(live, role and 'people.view' or 'vehicle.view', subject) then return false, 'restricted' end
            if not role then
                local plate, model = registration(subject.id:sub(3))
                if plate ~= sourceCall.plate or model ~= sourceCall.model then return false, 'not_found' end
            end
            return true
        end or origin and function(live)
            local latest, why = dispatch.read(live, origin.id)
            if not latest then return false, why end
            for _, officer in ipairs(origin.units) do
                if not mdt.can(live, 'officers.view', { type = 'officer', id = officer.id }) then return false, 'restricted' end
            end
            return true
        end or nil,
    })
    if not ok and origin then
        local existing, why = reuseReport(a, origin.id)
        if existing or why then return existing, why end
    end
    if not ok then return nil, err end

    local snapshot = { title = title, kind = kind, location = location, occurred = occurred, status = 'draft' }
    mdt.revisions.save(a, 'report', id, snapshot, { summary = 'Created', force = true })
    common.changed('report', id, 'reports.view')
    return { id = id }
end

mdt.callback('records.reports.create', { perm = 'reports.create' }, function(a, data)
    if data.call == nil then return createReport(a, data) end
    local id = validate.int(data.call, 1, 2147483647)
    if not id then return nil, 'bad_request' end
    -- Serialize this call across authors before taking any report lock. The
    -- nullable unique key also protects simultaneous database transactions.
    return serial('records:dispatch:' .. id, createReport, a, data)
end)

mdt.callback('records.reports.update', { perm = 'reports.edit' }, function(a, data)
    return write(a, data, function(row)
        local ok, why = editable(a, row)
        if not ok then return nil, why end

        local before = fields(row)
        local title = data.title == nil and row.title or validate.text(data.title, 160)
        local kind = data.kind == nil and row.kind or validate.enum(data.kind, KINDS)
        local location = data.location == nil and before.location or validate.text(data.location, 160, true)
        local occurred = data.occurred == nil and before.occurred or (data.occurred == 0 and 0 or common.time(data.occurred))
        if not title then return nil, 'bad_title' end
        if not kind or not location or not occurred then return nil, 'bad_request' end

        local after = { title = title, kind = kind, location = location, occurred = occurred, status = row.status }
        if not mdt.audit.diff(before, after) then return true end

        local saved, err = saveContent(a, row.id, {
            { query = "UPDATE blue_mdt_reports SET title = ?, kind = ?, location = NULLIF(?, ''), occurred_at = FROM_UNIXTIME(NULLIF(?, 0)) WHERE id = ?",
                values = { title, kind, location, occurred, row.id } },
        }, nil, kind)
        if not saved then return nil, err end

        common.history(a, 'report', row.id, 'reports.edit', before, after, 'Details changed', after)
        common.changed('report', row.id, 'reports.view')
        return true
    end)
end)

mdt.callback('records.reports.people', { perm = 'reports.edit', maxBytes = 8192 }, function(a, data)
    if type(data.people) ~= 'table' or #data.people > MAX_PEOPLE then return nil, 'too_many' end
    local list, seen, civilians, officers = {}, {}, {}, {}
    for _, entry in ipairs(data.people) do
        local cid = type(entry) == 'table' and validate.citizenid(entry.citizenid)
        local role = type(entry) == 'table' and validate.enum(entry.role, ROLES)
        if not cid or not role then return nil, 'bad_request' end
        local key = role .. ':' .. cid
        if not seen[key] then
            seen[key] = true
            list[#list + 1] = { citizenid = cid, role = role }
            local bucket = role == 'officer' and officers or civilians
            if not common.has(bucket, cid) then bucket[#bucket + 1] = cid end
        end
    end
    if #civilians > 0 and not mdt.can(a, 'people.view') then return nil, 'no_permission' end

    return write(a, data, function(row)
        local ok, why = editable(a, row)
        if not ok then return nil, why end

        if data.listVersion == nil or data.listVersion ~= row.listVersion then return nil, 'report_conflict' end
        -- Never trust client citizenids: civilians must be characters, officers MDT members.
        local real = common.existing(civilians)
        local members, err = common.members(officers)
        if not members then return nil, err end
        for _, p in ipairs(list) do
            if (p.role == 'officer' and not members[p.citizenid]) or (p.role ~= 'officer' and not real[p.citizenid]) then return nil, 'unknown_person' end
        end

        local before = peopleKeys(peopleOf(row.id))
        local after = peopleKeys(list)
        local statements = { { query = 'DELETE FROM blue_mdt_reports_people WHERE report_id = ?', values = { row.id } } }
        if #list > 0 then
            local marks, values = {}, {}
            for i, p in ipairs(list) do
                marks[i] = '(?, ?, ?, ?)'
                values[#values + 1], values[#values + 2], values[#values + 3], values[#values + 4] = row.id, p.citizenid, p.role, i
            end
            statements[2] = { query = 'INSERT INTO blue_mdt_reports_people (report_id, citizenid, role, sort) VALUES ' .. table.concat(marks, ', '), values = values }
        end
        -- Charges belong to suspects: removing a suspect removes their charges.
        local suspects = {}
        for _, p in ipairs(list) do if p.role == 'suspect' then suspects[#suspects + 1] = p.citizenid end end
        if #suspects > 0 then
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_reports_charges WHERE report_id = ? AND citizenid NOT IN (?)', values = { row.id, suspects } }
        else
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_reports_charges WHERE report_id = ?', values = { row.id } }
        end

        statements[#statements + 1] = bumpLists(row.id)
        -- Naming civilians needs people.view: rechecked on the live actor together with the content guard.
        local saved, failure = saveContent(a, row.id, statements, function(live)
            for _, cid in ipairs(civilians) do
                if not mdt.can(live, 'people.view', { type = 'person', id = cid }) then return false, 'no_permission' end
            end
            for _, cid in ipairs(officers) do
                if cid ~= live.citizenid and not mdt.can(live, 'officers.view', { type = 'officer', id = cid }) then return false, 'no_permission' end
            end
            return true
        end)
        if not saved then return nil, failure end

        common.history(a, 'report', row.id, 'reports.edit', { people = before }, { people = after }, 'People changed')
        common.changed('report', row.id, 'reports.view')
        return peopleOf(row.id)
    end)
end)

---A stored charge as history compares it: every copied value, so a same-code law revision shows.
---@param c table
---@return string
local function chargeKey(c)
    return ('%s %s %s (%s, fine %d, jail %d, points %d) x%d'):format(c.citizenid, c.code, c.title, c.class, c.fine, c.jail, c.points, c.count)
end

mdt.callback('records.reports.charges', { perm = 'reports.edit', maxBytes = 12000 }, function(a, data)
    if type(data.charges) ~= 'table' or #data.charges > MAX_CHARGES then return nil, 'too_many' end

    return write(a, data, function(row)
        local ok, why = editable(a, row)
        if not ok then return nil, why end

        if data.listVersion == nil or data.listVersion ~= row.listVersion then return nil, 'report_conflict' end
        local suspects = {}
        for _, p in ipairs(peopleOf(row.id)) do if p.role == 'suspect' then suspects[p.citizenid] = true end end
        local existing = {}
        for _, c in ipairs(MySQL.query.await('SELECT id, citizenid, code, title, class, fine, jail_months AS jail, points, count FROM blue_mdt_reports_charges WHERE report_id = ?', { row.id }) or {}) do
            existing[c.id] = c
        end

        local keep, adds, wanted = {}, {}, {}
        for _, entry in ipairs(data.charges) do
            if type(entry) ~= 'table' then return nil, 'bad_request' end
            local count = entry.count == nil and 1 or validate.int(entry.count, 1, 99)
            if not count then return nil, 'bad_request' end
            if entry.id ~= nil then
                local rowId = validate.int(entry.id, 1)
                if not rowId or not existing[rowId] or keep[rowId] then return nil, 'bad_request' end
                keep[rowId] = count
            else
                local cid, chargeId = validate.citizenid(entry.citizenid), validate.id(entry.chargeId)
                if not cid or not chargeId then return nil, 'bad_request' end
                if not suspects[cid] then return nil, 'not_a_suspect' end
                adds[#adds + 1] = { citizenid = cid, chargeId = chargeId, count = count }
                if not common.has(wanted, chargeId) then wanted[#wanted + 1] = chargeId end
            end
        end

        -- New charges are copied from the current penal code; kept ones keep their stored copy.
        local copies, err = common.charges(wanted)
        if not copies then return nil, err end

        -- Changed when a row is added, removed or recounted: replacing a charge with its current version is a
        -- change even when the code and count match.
        local changed = #adds > 0
        local before, after, keptIds = {}, {}, {}
        for rowId, c in pairs(existing) do
            before[#before + 1] = chargeKey(c)
            if keep[rowId] ~= c.count then changed = true end
        end
        if not changed then return true end
        local statements = {}
        for rowId, count in pairs(keep) do
            local c = existing[rowId]
            keptIds[#keptIds + 1] = rowId
            after[#after + 1] = chargeKey({ citizenid = c.citizenid, code = c.code, title = c.title, class = c.class, fine = c.fine, jail = c.jail, points = c.points, count = count })
            if c.count ~= count then
                statements[#statements + 1] = { query = 'UPDATE blue_mdt_reports_charges SET count = ? WHERE id = ? AND report_id = ?', values = { count, rowId, row.id } }
            end
        end
        if #keptIds > 0 then
            table.insert(statements, 1, { query = 'DELETE FROM blue_mdt_reports_charges WHERE report_id = ? AND id NOT IN (?)', values = { row.id, keptIds } })
        else
            table.insert(statements, 1, { query = 'DELETE FROM blue_mdt_reports_charges WHERE report_id = ?', values = { row.id } })
        end
        if #adds > 0 then
            local marks, values = {}, {}
            for i, add in ipairs(adds) do
                local c = copies[add.chargeId]
                marks[i] = '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)'
                for _, v in ipairs({ row.id, add.citizenid, c.id, c.code, c.title, c.class, c.fine, c.jail, c.points, add.count, a.citizenid }) do values[#values + 1] = v end
                after[#after + 1] = chargeKey({ citizenid = add.citizenid, code = c.code, title = c.title, class = c.class, fine = c.fine, jail = c.jail, points = c.points, count = add.count })
            end
            statements[#statements + 1] = { query = 'INSERT INTO blue_mdt_reports_charges (report_id, citizenid, charge_id, code, title, class, fine, jail_months, points, count, added_by) VALUES '
                .. table.concat(marks, ', '), values = values }
        end
        table.sort(before)
        table.sort(after)

        statements[#statements + 1] = bumpLists(row.id)
        local saved, failure = saveContent(a, row.id, statements)
        if not saved then return nil, failure end

        common.history(a, 'report', row.id, 'reports.edit', { charges = before }, { charges = after }, 'Charges changed')
        common.changed('report', row.id, 'reports.view')
        return true
    end)
end)

-- A police stage is an editorial marker only. It never changes read access, public visibility or edit rights.
mdt.callback('records.reports.stage', { perm = 'reports.edit' }, function(a, data)
    local id, status = validate.id(data.id), validate.enum(data.status, STAGE_FROM)
    if not id or not status then return nil, 'bad_request' end
    local allowed, why = mdt.can(a, 'reports.edit', target(id))
    if not allowed then return nil, why end

    return write(a, data, function(row)
        if not row.direct or row.status ~= STAGE_FROM[status] then return nil, 'bad_status' end
        local saved, err = saveStatus(a, row, {
            query = 'UPDATE blue_mdt_reports SET status = ? WHERE id = ?', values = { status, row.id },
        })
        if not saved then return nil, err end

        local after = fields(row)
        after.status = status
        local label = status == 'published' and 'Published' or 'Marked as draft'
        common.history(a, 'report', row.id, 'reports.stage', fields(row), after, label, after)
        common.changed('report', row.id, 'reports.view')
        return status
    end)
end)

mdt.callback('records.reports.submit', { perm = 'reports.edit' }, function(a, data)
    return write(a, data, function(row)
        if row.direct or (row.status ~= 'draft' and row.status ~= 'returned') then return nil, 'bad_status' end
        local ok, why = editable(a, row)
        if not ok then return nil, why end

        -- Submitting freezes the narrative: inside docs.lock, edits already accepted are saved first and none
        -- lands after the status changes.
        local saved, err = mdt.docs.lock('report', row.id, function()
            return saveStatus(a, row, {
                query = "UPDATE blue_mdt_reports SET status = 'submitted', submitted_at = NOW() WHERE id = ?", values = { row.id },
            })
        end)
        if not saved then return nil, err end

        local after = fields(row)
        after.status = 'submitted'
        common.history(a, 'report', row.id, 'reports.submit', fields(row), after, 'Submitted for approval', after)
        common.changed('report', row.id, 'reports.view')
        return 'submitted'
    end)
end)

mdt.callback('records.reports.review', { perm = 'reports.approve' }, function(a, data)
    local step = DECISIONS[data.decision]
    local note = validate.text(data.note or '', 500, true)
    if not step or not note then return nil, 'bad_request' end

    return write(a, data, function(row)
        if row.direct or row.status ~= step.from then return nil, 'bad_status' end
        if not mdt.can(a, 'reports.approve', target(row.id)) then return nil, 'no_permission' end
        -- Separation of duties is a workflow rule, not access: nobody approves their own report, super-admins included.
        if step.to == 'approved' and row.author == a.citizenid then return nil, 'own_report' end

        -- Inside docs.lock: the narrative's accepted edits are saved, the status changes, and every open editor
        -- is rechecked before any queued edit runs, so nothing is written after the step.
        local saved, err = mdt.docs.lock('report', row.id, function()
            return saveStatus(a, row, {
                query = "UPDATE blue_mdt_reports SET status = ?, reviewed_by = ?, reviewed_by_name = ?, reviewed_at = NOW(), review_note = NULLIF(?, '') WHERE id = ?",
                values = { step.to, a.citizenid, a.name or '', note, row.id },
            }, step)
        end)
        if not saved then return nil, err end

        local after = fields(row)
        after.status = step.to
        common.history(a, 'report', row.id, 'reports.approve', fields(row), after, step.label, after)
        if row.author ~= a.citizenid then
            -- Delivered only while the author may still read the report.
            mdt.notify.send(row.author, {
                kind = 'approval',
                title = ('Report #%d %s'):format(row.number, step.verb),
                body = note ~= '' and note or nil,
                link = { page = 'report', params = { id = row.id } },
                protected = { doc = 'report.body', id = row.id },
            })
        end
        common.changed('report', row.id, 'reports.view')
        return step.to
    end)
end)

mdt.callback('records.reports.delete', { perm = 'reports.delete' }, function(a, data)
    return write(a, data, function(row)
        -- Published police reports must be marked as drafts. Approved reports require reopening.
        if not deletable(row) then return nil, 'report_locked' end
        if not mdt.can(a, 'reports.delete', target(row.id)) then return nil, 'no_permission' end
        if linkedWarrant(row.id) then return nil, 'report_in_use' end
        local pushDeleted = common.deleting('report', row.id, 'reports.view')

        local ok, err = mdt.records.delete(a, 'report', row.id, {
            { query = 'DELETE FROM blue_mdt_reports WHERE id = ?', values = { row.id } },
            { query = 'DELETE FROM blue_mdt_reports_people WHERE report_id = ?', values = { row.id } },
            { query = 'DELETE FROM blue_mdt_reports_charges WHERE report_id = ?', values = { row.id } },
            { query = 'DELETE FROM blue_mdt_cases_reports WHERE report_id = ?', values = { row.id } },
            { query = "DELETE FROM blue_mdt_evidence_links WHERE record_type = 'report' AND record_id = ?", values = { row.id } },
        })
        if not ok then return nil, err end

        -- The revisions go with the record; the audit keeps what was deleted.
        mdt.audit.log(a, { action = 'reports.delete', record = target(row.id), details = { number = row.number, title = row.title, status = row.status } })
        pushDeleted()
        return true
    end)
end)

mdt.callback('records.charges.search', { read = true, perm = 'reports.view' }, function(_, data)
    if data.favourites then
        if type(data.favourites) ~= 'table' or #data.favourites > 12 then return nil, 'bad_request' end
        local ids = validate.list(data.favourites, 12, validate.id)
        if not ids or #ids == 0 then return {} end
        return common.searchCharges('', 12, ids)
    end
    return common.searchCharges(validate.text(data.query, 64, true) or '', 25)
end)
