-- Warrants. Either issued at once (`warrants.create`), or asked for by an officer (`warrants.request`) and signed or
-- refused by a judge. An asked-for warrant is not `open` before the signature, so it makes nobody wanted.
return function(mdt, helpers)
    local v = mdt.validate
    local serial = require 'server.core.serial'
    local booking = require 'modules.people.booking'
    local announce = require 'modules.announce.emit'
    local person, charges, changed, mayCreate, uuid = helpers.person, helpers.charges, helpers.changed, helpers.mayCreate, helpers.uuid
    local system = mdt.system()
    local JUSTICE <const>, LAW <const> = { doj = true }, { police = true, doj = true }
    local silent <const> = { silent = true, nowatch = true }

    local function ref(id) return { type = 'warrant', id = id } end
    local function read(id)
        return MySQL.single.await('SELECT *, expires_at<=NOW() AS expired FROM blue_mdt_people_warrants WHERE id=?', { id })
    end

    -- A judge decides on what any department asks. Without a judge, whoever may issue warrants in the department
    -- that asked can. Nobody signs their own request.
    local function mayDecide(a, row)
        if row.status ~= 'requested' or not mdt.can(a, 'warrants.view', ref(row.id), silent) then return false, 'no_permission' end
        if not mdt.access.heldBy(a, 'warrants.create', JUSTICE) and not mdt.can(a, 'warrants.create', ref(row.id), silent) then return false, 'no_permission' end
        if row.request_actor == a.citizenid then return false, 'own_request' end
        return true
    end

    -- An open warrant can be served by any officer who may ask for one, whoever it belongs to. Closing it takes its own
    -- department or a judge. A request belongs to the department that asked: it takes it back, or asks again.
    local function mayMove(a, row, to)
        if not mdt.can(a, 'warrants.view', ref(row.id), silent) then return false end
        if row.status ~= 'open' then return mdt.can(a, 'warrants.request', ref(row.id), silent) end
        return mdt.can(a, 'warrants.edit', ref(row.id), silent)
            or to == 'served' and mdt.access.heldBy(a, 'warrants.request', LAW)
            or to == 'closed' and mdt.access.heldBy(a, 'warrants.create', JUSTICE)
    end

    -- Judges on duty hear about a request. Is none there, whoever else may sign it does. Staff without a role in it are
    -- left alone. A message outlives later access changes, so it names nobody.
    local function tellDeciders(a, id)
        local row = read(id)
        local judges, others = {}, {}
        for _, src in ipairs(row and GetPlayers() or {}) do
            local who = mdt.actor(tonumber(src))
            local held, list = who and mayDecide(who, row) and mdt.granting(who, 'warrants.create') or {}, others
            for _, department in ipairs(held) do
                if (mdt.directory.get(department) or {}).type == 'doj' then list = judges end
            end
            if #held > 0 then list[#list + 1] = who.citizenid end
        end
        for _, cid in ipairs(#judges > 0 and judges or others) do
            mdt.notify.send(cid, { kind = 'approval', title = 'A warrant waits for your signature', link = { page = 'people-warrant', params = { id = id } } })
        end
        return #judges, #others
    end

    local function save(a, data, link, asked)
        local row, err = person(a, data.id)
        if not row then return nil, err end
        local key = v.id(data.request)
        if not key then return nil, 'bad_request' end
        return serial('people:warrantRequest:' .. a.citizenid .. ':' .. key, function()
            local prior = MySQL.single.await('SELECT id,status FROM blue_mdt_people_warrants WHERE request_actor=? AND request_key=?', { a.citizenid, key })
            if prior then
                if not mdt.can(a, 'warrants.view', ref(prior.id)) then return nil, 'no_permission' end
                return { id = prior.id, kind = 'warrant', status = prior.status }
            end
            local title, hours, reason = v.text(data.title, 160), v.int(data.hours, 1, 720), v.text(data.reason, 2000)
            local scope = data.search == true and v.text(data.scope, 300) or nil
            if not title or not hours or asked and not reason or data.search == true and not scope then return nil, 'bad_request' end
            local source = link and link.report or scope and v.id(data.report) or nil
            if source and not mdt.can(a, 'reports.view', { type = 'report', id = source }) then return nil, 'no_permission' end
            local copies, why = {}, nil
            -- A search needs a place, not an offence.
            if link or not scope or type(data.charges) == 'table' and #data.charges > 0 then copies, why = charges(data.charges, link) end
            if not copies then return nil, why end
            local id, status = uuid(), asked and 'requested' or 'open'
            if not mdt.can(a, 'people.view', { type = 'person', id = row.citizenid }) or not mayCreate(a, asked and 'warrants.request' or 'warrants.create') then return nil, 'no_permission' end
            local ok, refused = booking.create(a, 'warrant', id, {
                { query = [[INSERT INTO blue_mdt_people_warrants (id,citizenid,title,charges,expires_at,request_actor,request_key,report_id,status,hours,reason,scope,asked_name,source_report)
                    VALUES (?,?,?,?,DATE_ADD(NOW(), INTERVAL ? HOUR),?,?,NULLIF(?,''),?,?,NULLIF(?,''),NULLIF(?,''),?,NULLIF(?,''))]],
                    values = { id, row.citizenid, title, json.encode(copies), hours, a.citizenid, key, link and link.report or '', status, hours, reason or '', scope or '', a.name or '', source or '' } },
            }, link, nil, asked and 'request' or nil)
            if not ok then return nil, refused end
            changed(a, 'warrant', id, { citizenid = row.citizenid, title = title, charges = copies, hours = hours, status = status, reason = reason, scope = scope },
                asked and 'Warrant asked for' or 'Warrant issued')
            local result = { id = id, kind = 'warrant', status = status }
            if asked then result.judges, result.others = tellDeciders(a, id)
            -- A search that is announced finds nothing.
            elseif not scope then announce.emit('warrant.issued', ref(id), { citizenid = row.citizenid }) end
            return result
        end)
    end

    -- A report has one arrest warrant for each suspect. It can have any number of searches.
    local function start(a, data, asked)
        if data.search == true then return save(a, data, nil, asked) end
        return booking.run(a, data, 'warrant', function(link) return save(a, data, link, asked) end)
    end
    mdt.callback('people.issueWarrant', { perm = 'warrants.create' }, function(a, data) return start(a, data, false) end)
    mdt.callback('people.requestWarrant', { perm = 'warrants.request' }, function(a, data) return start(a, data, true) end)

    ---Writes one step under the record's lock, after asking again whether it is still allowed. The system writer is
    ---used because a judge or another force has no edit right on this department's record.
    local function step(a, row, to, statement, may, summary, fields)
        local ok, err = system.update('warrant', row.id, { statement }, { reason = 'People: warrant ' .. row.status .. ' -> ' .. to, check = function()
            local live = read(row.id)
            if not live or live.status ~= row.status then return false, 'bad_transition' end
            if to == 'served' and tonumber(live.expired) == 1 then return false, 'bad_transition' end
            local allowed, why = may(a, live, to)
            return allowed, why or 'no_permission'
        end })
        if not ok then return nil, err end
        local snapshot = { citizenid = row.citizenid, title = row.title, status = to, charges = v.json(row.charges, {}) }
        for key, value in pairs(fields or {}) do snapshot[key] = value end
        changed(a, 'warrant', row.id, snapshot, summary)
        return true
    end

    mdt.callback('people.decideWarrant', { perm = 'warrants.create' }, function(a, data)
        local id, note = v.id(data.id), v.text(data.note or '', 500, true)
        if not id or not note or type(data.sign) ~= 'boolean' or not data.sign and note == '' then return nil, 'bad_request' end
        return serial('people:warrant:' .. id, function()
            local row = read(id)
            if not row then return nil, 'not_found' end
            if row.status ~= 'requested' then return nil, 'bad_transition' end
            local allowed, why = mayDecide(a, row)
            if not allowed then return nil, why end
            local to = data.sign and 'open' or 'denied'
            local ok, err = step(a, row, to, {
                query = [[UPDATE blue_mdt_people_warrants SET status=?,decided_by=?,decided_name=?,decided_at=NOW(),decided_note=NULLIF(?,''),
                    expires_at=DATE_ADD(NOW(), INTERVAL hours HOUR) WHERE id=? AND status='requested']],
                values = { to, a.citizenid, a.name or '', note, id },
            }, mayDecide, data.sign and 'Warrant signed' or 'Warrant refused', { note = note })
            if not ok then return nil, err end
            if data.sign and not row.scope then announce.emit('warrant.issued', ref(id), { citizenid = row.citizenid }) end
            if row.request_actor then
                mdt.notify.send(row.request_actor, { kind = 'approval', title = data.sign and 'Your warrant was signed' or 'Your warrant was refused',
                    link = { page = 'people-warrant', params = { id = id } } })
            end
            return { status = to }
        end)
    end)

    local STEPS <const> = {
        served = { from = { open = true }, summary = 'Warrant served' },
        expired = { from = { open = true }, summary = 'Warrant expired' },
        closed = { from = { open = true }, summary = 'Warrant closed' },
        withdrawn = { from = { requested = true, denied = true }, summary = 'Request withdrawn' },
        requested = { from = { denied = true, withdrawn = true }, summary = 'Warrant asked for again' },
    }

    local function reportDepartment(a)
        if a.superadmin then return a.primary end
        local common = require 'modules.records.common'
        local create, edit = mdt.granting(a, 'reports.create'), mdt.granting(a, 'reports.edit')
        local department = common.has(create, a.primary) and a.primary or create[1]
        if department and common.has(edit, department) and mdt.can(a, 'reports.view', nil, silent) then return department end
    end

    local function canReadArrest(a, row)
        return not row.scope and mdt.loaded('records') and mdt.can(a, 'people.view', { type = 'person', id = row.citizenid }, silent)
            and (not row.report_id or mdt.can(a, 'reports.view', { type = 'report', id = row.report_id }, silent))
    end

    -- A standalone warrant has no charge source yet. Bind the new report, its
    -- suspect and charges and service in the same transaction as its envelope.
    local function newArrest(a, row, report)
        local department = reportDepartment(a)
        if not department then return nil, 'no_permission' end
        local issued = v.json(row.charges, {})
        if type(issued) ~= 'table' then return nil, 'charge_unavailable' end
        local originals = {}
        for _, charge in ipairs(issued) do
            if type(charge) ~= 'table' or not v.id(charge.id) then return nil, 'charge_unavailable' end
            charge.count = charge.count or 1
            originals[charge.id] = charge
        end
        local copies, err = charges(issued)
        if not copies then return nil, err end
        local title, occurred = v.text('Arrest on warrant: ' .. row.title, 160), os.time()
        local statements = {
            { query = [[UPDATE blue_mdt_people_warrants SET report_id=?,status='served',resolved_at=NOW()
                WHERE id=? AND status='open' AND report_id IS NULL AND expires_at>NOW()]], values = { report, row.id } },
            -- The primary key is NOT NULL. A lost claim must roll back the whole draft.
            { query = [[INSERT INTO blue_mdt_reports (id,title,kind,occurred_at,author,author_name)
                VALUES ((SELECT report_id FROM blue_mdt_people_warrants WHERE id=? AND report_id=?),?,'arrest',FROM_UNIXTIME(?),?,?)]],
                values = { row.id, report, title, occurred, a.citizenid, a.name or '' } },
            { query = [[INSERT INTO blue_mdt_reports_people (report_id,citizenid,role,sort)
                VALUES (?,?,'officer',0),(?,?,'suspect',1)]], values = { report, a.citizenid, report, row.citizenid } },
        }
        for _, c in ipairs(copies) do
            local original = originals[c.id]
            if not original or original.fine ~= c.fine or original.jail_months ~= c.jail_months
                or original.points ~= c.points or original.class ~= c.class then return nil, 'charge_unavailable' end
            statements[#statements+1] = {
                query = [[INSERT INTO blue_mdt_reports_charges (report_id,citizenid,charge_id,code,title,class,fine,jail_months,points,count,added_by)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?)]],
                values = { report, row.citizenid, c.id, c.code, c.title, c.class, c.fine, c.jail_months, c.points, c.count, a.citizenid },
            }
        end
        local ok, why = mdt.records.create(a, 'report', report, statements, {
            department = department, category = 'arrest', check = function(live)
                local w = read(row.id)
                if not w or w.status ~= 'open' or w.report_id or w.source_report or tonumber(w.expired) == 1
                    or w.citizenid ~= row.citizenid or w.charges ~= row.charges then return false, 'bad_transition' end
                if not canReadArrest(live, w) or not mayMove(live, w, 'served') or reportDepartment(live) ~= department then
                    return false, 'no_permission'
                end
                return true
            end,
        })
        if not ok then return nil, why end
        mdt.revisions.save(a, 'report', report, { title = title, kind = 'arrest', occurred = occurred, location = '', status = 'draft' },
            { summary = 'Created on warrant', force = true })
        changed(a, 'warrant', row.id, { citizenid = row.citizenid, title = row.title, status = 'served', charges = issued }, STEPS.served.summary)
        return true
    end

    mdt.callback('people.arrestWarrant', { perm = 'warrants.view' }, function(a, data)
        local id = v.id(data.id)
        if not id then return nil, 'bad_request' end
        return serial('people:warrant:' .. id, function()
            local row = read(id)
            if not row or row.id ~= id or not mdt.can(a, 'warrants.view', ref(id)) or not canReadArrest(a, row) then
                return nil, 'no_permission'
            end
            -- A lost reply, reconnect or second officer only reopens the saved report.
            if row.status == 'served' and row.report_id then return { id = row.report_id } end
            if row.status ~= 'open' or tonumber(row.expired) == 1 then return nil, 'bad_transition' end
            if not mayMove(a, row, 'served') then return nil, 'no_permission' end
            if row.source_report and row.source_report ~= row.report_id then return nil, 'stale' end
            local common = require 'modules.records.common'
            local report = row.report_id or common.newId()
            if not report then return nil, 'id_unavailable' end
            local ok, err = mdt.records.lockMany({ { 'warrant', id }, { 'person', row.citizenid }, { 'report', report } }, function()
                if not row.report_id then return newArrest(a, row, report) end
                return step(a, row, 'served', {
                    query = "UPDATE blue_mdt_people_warrants SET status='served',resolved_at=NOW() WHERE id=? AND status='open'",
                    values = { id },
                }, function(actor, w)
                    if w.scope or w.report_id ~= report or w.citizenid ~= row.citizenid then return false, 'stale' end
                    if not mayMove(actor, w, 'served') then return false, 'no_permission' end
                    return booking.matchesWarrant(actor, w)
                end, STEPS.served.summary)
            end)
            if not ok then return nil, err end
            common.changed('report', report, 'reports.view')
            announce.emit('warrant.resolved', ref(id), { citizenid = row.citizenid, status = 'served' })
            if not mdt.can(a, 'reports.view', { type = 'report', id = report }) then return nil, 'no_permission' end
            return { id = report }
        end)
    end)

    mdt.callback('people.resolveWarrant', { custom = true, reason = 'Each step has its own right, checked on this warrant and again under its lock.' }, function(a, data)
        local id, to = v.id(data.id), v.enum(data.status, STEPS)
        local reason = to == 'requested' and v.text(data.reason, 2000) or nil
        if not id or not to or to == 'requested' and not reason then return nil, 'bad_request' end
        return serial('people:warrant:' .. id, function()
            local row = read(id)
            if not row or not mayMove(a, row, to) then return nil, 'no_permission' end
            local past = tonumber(row.expired) == 1
            if not STEPS[to].from[row.status] or to == 'expired' and not past or to == 'served' and past then return nil, 'bad_transition' end
            local ok, err = step(a, row, to, to == 'requested'
                and { query = "UPDATE blue_mdt_people_warrants SET status='requested',reason=? WHERE id=? AND status=?", values = { reason, id, row.status } }
                or { query = 'UPDATE blue_mdt_people_warrants SET status=?,resolved_at=NOW() WHERE id=? AND status=?', values = { to, id, row.status } },
                mayMove, STEPS[to].summary, { reason = reason })
            if not ok then return nil, err end
            if to == 'requested' then tellDeciders(a, id)
            elseif row.status == 'open' and not row.scope then announce.emit('warrant.resolved', ref(id), { citizenid = row.citizenid, status = to }) end
            return true
        end)
    end)

    ---What the viewer may do with this warrant now, for the buttons on its page.
    return function(a, row)
        local open = row.status == 'open'
        local serve = open and mayMove(a, row, 'served')
        return {
            decide = (mayDecide(a, row)), serve = serve, close = open and mayMove(a, row, 'closed'),
            arrest = serve and canReadArrest(a, row) and (row.report_id ~= nil or reportDepartment(a) ~= nil),
            expire = open and mayMove(a, row, 'expired'), ask = STEPS.requested.from[row.status] and mayMove(a, row) or false,
            withdraw = STEPS.withdrawn.from[row.status] and mayMove(a, row) or false,
        }
    end
end
