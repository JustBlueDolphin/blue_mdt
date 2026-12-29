-- Department training and police employment. Individual MDT roles use Management.
local mdt = require 'server.mdt'
local policy = require 'modules.pd.policy'
local files = require 'modules.pd.files'
local specialties = require 'modules.pd.specialties'
local validate = mdt.validate

mdt.permission('pd.view', 'View PD personnel', 'See officers and certification status in your police department on duty.',
    { category = 'PD Management', default = { police = 0 } })
mdt.permission('pd.certify', 'Certify officers', 'Certify officers below your Qbox grade. Ranked units also require unit leadership or Manage PD certifications.',
    { category = 'PD Management', default = { police = 2 } })
mdt.permission('pd.train', 'Train officers', 'Review training history and record training or follow-ups for officers below your Qbox grade.',
    { category = 'PD Management', default = { police = 2 } })
mdt.permission('pd.manage', 'Manage PD certifications', 'Edit certifications and rank titles, review personnel history and appoint leads with Certify officers.',
    { category = 'PD Management', default = { police = 3 } })
mdt.permission('staff.view', 'View department training', 'See staff and certification status in your non-police department on duty.',
    { category = 'Department training', default = { doj = 0, ems = 0, civil = 0, lawyer = 0 } })
mdt.permission('staff.certify', 'Certify staff', 'Certify staff below your Qbox grade. Ranked units also require unit leadership or Manage staff certifications.',
    { category = 'Department training', default = { doj = 2, ems = 2, civil = 2, lawyer = 2 } })
mdt.permission('staff.train', 'Train staff', 'Review training history and record training or follow-ups for staff below your Qbox grade.',
    { category = 'Department training', default = { doj = 2, ems = 2, civil = 2, lawyer = 2 } })
mdt.permission('staff.manage', 'Manage staff certifications', 'Edit certifications and rank titles, review personnel history and appoint leads with Certify staff.',
    { category = 'Department training', default = { doj = 3, ems = 3, civil = 3, lawyer = 3 } })

require('modules.pd.employment').register()
require('modules.pd.pay').register()

-- Both sets of routes belong to the pd module. The registered route selects the
-- permission family, and only the server's current department determines the service.
local function endpoint(name, permission, handler)
    for _, namespace in ipairs({ 'pd', 'staff' }) do
        local prefix = namespace == 'pd' and 'pd.' or 'pd.staff.'
        local options = { read = permission == 'view', perm = namespace .. '.' .. permission }
        mdt.callback(prefix .. name, options, function(a, data)
            local dept, err = policy.scope(a, data.department, namespace, permission ~= 'view' and permission or nil)
            if not dept then return nil, err end
            return handler(a, data, dept, permission)
        end)
    end
end

local function number(value, min, max)
    if type(value) == 'number' then return validate.int(value, min or 1, max or 4294967295) end
end

-- Reject overlong submissions instead of silently shortening a name, reason or training record.
local function text(value, max, optional, multiline)
    if value == nil and optional then return '' end
    if type(value) ~= 'string' or value:find('[%z\1-\8\11\12\14-\31\127]') then return nil end
    if not multiline and value:find('%c') then return nil end
    local length = utf8.len(value)
    if length and length <= max then return validate.text(value, max, optional) end
end

local function pagination(data)
    if data.page ~= nil and not number(data.page, 1, 100000) then return nil end
    if data.perPage ~= nil and not number(data.perPage, 1, mdt.config.limits.pageSize) then return nil end
    return validate.page(data, 25)
end

endpoint('mine', 'view', function(a, data, dept)
    if data.citizenid ~= nil then return nil, 'bad_request' end
    return files.mine(a, dept)
end)

local FILTERS <const> = { all = true, due = true, expired = true, followup = true }
endpoint('overview', 'view', function(a, data, dept)
    local page, query = pagination(data), text(data.query, 64, true)
    local filter = data.filter == nil and 'all' or validate.enum(data.filter, FILTERS)
    local certificate = number(data.certificate)
    local rank = number(data.specialtyRank, 1, 10)
    local eligibleFor = number(data.eligibleFor)
    if not page or not query or not filter or (data.certificate ~= nil and not certificate) then return nil, 'bad_request' end
    if data.specialtyRank ~= nil and (not rank or not certificate) then return nil, 'bad_request' end
    if data.eligibleFor ~= nil and (not eligibleFor or certificate or filter ~= 'all' or data.citizenid ~= nil) then
        return nil, 'bad_request'
    end
    local target = data.citizenid ~= nil and validate.citizenid(data.citizenid)
    if data.citizenid ~= nil and not target then return nil, 'bad_request' end
    specialties.initialise(dept)
    return files.overview(a, dept, page, query:lower(), filter, certificate, target, rank, eligibleFor)
end)

endpoint('file', 'view', function(a, data, dept)
    local page, cid = pagination(data), validate.citizenid(data.citizenid)
    if not page or not cid then return nil, 'bad_request' end
    return files.file(a, dept, cid, page)
end)

-- Each mutation is a single conditional UPDATE or append. Unique indexes also protect against
-- duplicate submissions from outside this resource instance. Never echo SQL or bound notes.
local function write(fn, sql, params, duplicate)
    local ok, value = pcall(fn, sql, params)
    if not ok and tostring(value):find('Duplicate entry', 1, true) then return nil, duplicate end
    if not ok or not value then return nil, 'transaction_failed' end
    if value == 0 then return nil, 'stale' end
    return value
end

endpoint('catalog.save', 'manage', function(a, data, dept)
    local id, version = number(data.id), number(data.version, 0)
    local name, description = text(data.name, 96), text(data.description, 500, true, true)
    local days = number(data.days, 0, 3650)
    local input = specialties.validate(data.ranks)
    if data.ranks ~= nil and not input then return nil, 'bad_request' end
    if not name or not description or not days or type(data.archived) ~= 'boolean'
        or (data.id ~= nil and (not id or not version or version < 1))
        or (data.id == nil and data.version ~= nil and version ~= 0) then return nil, 'bad_request' end
    specialties.initialise(dept)
    return mdt.records.lock('pd', dept.id, function()
        if not policy.current(a, dept, 'manage') then return nil, 'no_permission' end
        local ranks, reason = specialties.forSave(dept, id, version, input)
        if not policy.current(a, dept, 'manage') then return nil, 'no_permission' end
        if not ranks then return nil, reason end
        local now, archived = os.time(), data.archived and 1 or 0
        local result, failure
        if id then
            result, failure = write(MySQL.update.await, [[UPDATE blue_mdt_pd_catalog SET name = ?, description = ?,
                days = ?, archived = ?, specialty_ranks = NULLIF(?, ''), version = version + 1, updated_by = ?, updated_at = ?
                WHERE department_id = ? AND department_type = ? AND id = ? AND version = ?]],
                { name, description, days, archived, ranks, a.citizenid, now, dept.id, dept.type, id, version }, 'name_taken')
        else
            result, failure = write(MySQL.insert.await, [[INSERT INTO blue_mdt_pd_catalog
                (department_id, department_type, name, description, days, archived, specialty_ranks, created_by, created_at, updated_by, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, NULLIF(?, ''), ?, ?, ?, ?)]],
                { dept.id, dept.type, name, description, days, archived, ranks, a.citizenid, now, a.citizenid, now }, 'name_taken')
        end
        if not result then return nil, failure end
        policy.changed(a, dept, 'catalog.save')
        return { id = id or result }
    end)
end)

local function append(a, data, dept, permission, prepare)
    local cid = validate.citizenid(data.citizenid)
    if not cid then return nil, 'bad_request' end
    if cid == a.citizenid then return nil, 'no_permission' end

    local function supervise()
        local member, why = policy.subject(a, dept, cid)
        if not member then return nil, why end
        if not policy.current(a, dept, permission) then return nil, 'no_permission' end
        if not policy.canSupervise(a, dept, member) then return nil, 'above_rank' end
        return true
    end

    -- Serialise catalogue edits against awards and keep the officer's seal stable. Check before
    -- reading private events and again after the lookups in case the job or rank changed.
    return mdt.records.lockMany({ { 'pd', dept.id }, { 'officer', cid } }, function()
        local allowed, why = supervise()
        if not allowed then return nil, why end
        local now = os.time()
        local event, failure = prepare(cid, now)
        allowed, why = supervise()
        if not allowed then return nil, why end
        if not event then return nil, failure end
        if event == true then return true end -- exact retry of an already committed training entry
        -- The lock prevents concurrent rank changes. A timed appointment can still expire while
        -- the final visibility and employment checks are awaiting the database.
        if event.leadUntil and event.leadUntil <= os.time() then return nil, 'no_permission' end
        if event.previousTitle and event.expires and event.expires <= os.time() then return nil, 'invalid_transition' end

        local id, problem = write(MySQL.insert.await, [[INSERT INTO blue_mdt_pd_events
            (department_id, department_type, citizenid, kind, title, result, note, author, author_name, occurred_at,
             certificate_id, version, expires_at, request_id, followup_id, specialty_rank, specialty_title, previous_title)
            VALUES (?, ?, ?, ?, ?, NULLIF(?, ''), ?, ?, ?, ?, NULLIF(?, 0), NULLIF(?, 0),
                NULLIF(?, 0), NULLIF(?, ''), NULLIF(?, 0), NULLIF(?, 0), NULLIF(?, ''), NULLIF(?, ''))]],
            { dept.id, dept.type, cid, event.kind, event.title, event.result or '', event.note, a.citizenid,
              validate.text(a.name, 160) or 'Staff', now, event.certificate or 0, event.version or 0,
              event.expires or 0, event.request or '', event.followup or 0,
              event.specialtyRank or 0, event.specialtyTitle or '', event.previousTitle or '' }, 'stale')
        if not id then return nil, problem end
        policy.changed(a, dept, event.kind, cid, permission == 'train')
        return true
    end)
end

local ACTIONS <const> = { issue = true, renew = true, revoke = true, rank = true }
endpoint('certificate', 'certify', function(a, data, dept, permission)
    return append(a, data, dept, permission, function(cid, now)
        local certificate, version = number(data.certificate), number(data.version, 0)
        local catalogVersion = number(data.catalogVersion)
        local action = validate.enum(data.action, ACTIONS)
        local note = text(data.note, 1000, action ~= 'revoke', true)
        if not certificate or not version or not catalogVersion or not action or not note then return nil, 'bad_request' end
        local item = MySQL.single.await([[SELECT name, days, archived, version, specialty_ranks FROM blue_mdt_pd_catalog
            WHERE department_id = ? AND department_type = ? AND id = ?]], { dept.id, dept.type, certificate })
        if not item then return nil, 'not_found' end
        if action ~= 'revoke' and validate.bool(item.archived) then return nil, 'archived' end
        -- The confirmation shows the name, requirements and term at the time the form opened.
        if catalogVersion ~= item.version then return nil, 'stale' end
        local last = MySQL.single.await([[SELECT kind, version, expires_at, specialty_rank FROM blue_mdt_pd_events
            WHERE department_id = ? AND department_type = ? AND citizenid = ? AND certificate_id = ? ORDER BY version DESC LIMIT 1]],
            { dept.id, dept.type, cid, certificate })
        if version ~= (last and last.version or 0) then return nil, 'stale' end
        local status = last and files.status(last, now)
        local held = status and status ~= 'revoked'
        if (action == 'issue' and held) or (action ~= 'issue' and not held)
            or (action == 'renew' and status == 'active') then return nil, 'invalid_transition' end
        local ranks = specialties.read(item.specialty_ranks)
        local prior = held and last.specialty_rank or nil
        local rank, leadUntil, previousTitle, expires
        if #ranks > 0 and (action == 'issue' or action == 'rank') then
            rank = number(data.specialtyRank, 1, #ranks)
            if not rank then return nil, 'bad_request' end
        elseif data.specialtyRank ~= nil or action == 'rank' then
            return nil, 'bad_request'
        else
            rank = prior
        end
        if #ranks > 0 then
            if held and not ranks[prior] then return nil, 'invalid_transition' end
            local authorised
            authorised, leadUntil = specialties.authorise(a, dept, certificate, ranks, prior, rank, now)
            if not authorised then return nil, 'no_permission' end
        end
        if action == 'rank' then
            if status == 'expired' or rank == prior then return nil, 'invalid_transition' end
            action = rank > prior and 'promote' or 'demote'
            previousTitle, expires = ranks[prior], last.expires_at
        elseif action ~= 'revoke' and item.days > 0 then
            local start = status == 'due' and last.expires_at or now
            expires = start + item.days * 86400
        end
        return { kind = action, title = item.name, certificate = certificate, version = version + 1, expires = expires,
            note = note, specialtyRank = rank, specialtyTitle = ranks[rank], previousTitle = previousTitle, leadUntil = leadUntil }
    end)
end)

local RESULTS <const> = { passed = true, attended = true, followup = true }
endpoint('training', 'train', function(a, data, dept, permission)
    return append(a, data, dept, permission, function(cid)
        local title, note = text(data.title, 120), text(data.note, 1000, false, true)
        local result = validate.enum(data.result, RESULTS)
        local request = type(data.request) == 'string' and validate.id(data.request)
        if not title or not note or not result or not request then return nil, 'bad_request' end
        local prior = MySQL.single.await([[SELECT citizenid, title, result, note FROM blue_mdt_pd_events
            WHERE department_id = ? AND department_type = ? AND author = ? AND request_id = ?]],
            { dept.id, dept.type, a.citizenid, request })
        if prior then
            if prior.citizenid == cid and prior.title == title and prior.result == result and prior.note == note then return true end
            return nil, 'stale'
        end
        return { kind = 'training', title = title, result = result, request = request, note = note }
    end)
end)

endpoint('complete', 'train', function(a, data, dept, permission)
    return append(a, data, dept, permission, function(cid)
        local id, note = number(data.id), text(data.note, 1000, false, true)
        if not id or not note then return nil, 'bad_request' end
        local pending = MySQL.single.await([[SELECT title FROM blue_mdt_pd_events
            WHERE department_id = ? AND department_type = ? AND citizenid = ? AND id = ? AND kind = 'training' AND result = 'followup']],
            { dept.id, dept.type, cid, id })
        if not pending then return nil, 'not_found' end
        if MySQL.scalar.await('SELECT id FROM blue_mdt_pd_events WHERE department_id = ? AND department_type = ? AND followup_id = ?',
            { dept.id, dept.type, id }) then
            return nil, 'stale'
        end
        return { kind = 'complete', title = pending.title, followup = id, note = note }
    end)
end)
