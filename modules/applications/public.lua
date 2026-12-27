-- Made with AI. Civilian portal and MDT share these endpoints. The only applicant
-- identity they use is the signed-in Qbox character from the server.
local mdt = require 'server.mdt'
local fields = require 'modules.applications.fields'
local policy = require 'modules.applications.policy'
local store = require 'modules.applications.store'

local function public(src, data, fn)
    local a = mdt.actor(src)
    if not a then return nil, 'no_access' end
    local result, err = fn(a, data)
    if not mdt.current(a) then return nil, 'session_changed' end
    return result, err
end

local function card(row, dept)
    return {
        id = row.id, title = row.title, description = row.description, department = policy.summary(dept),
        version = row.version, updatedAt = row.updated_at,
    }
end

local function available(a, data)
    local page, perPage, query = fields.page(data)
    if not page then return nil, 'bad_request' end
    local rows = MySQL.query.await([[SELECT f.id, f.title, f.description, f.version, f.updated_at, f.state,
        f.department_id, f.department_type, f.audience, r.status, r.id AS receipt
        FROM blue_mdt_application_forms f LEFT JOIN blue_mdt_application_responses r
            ON r.form_id = f.id AND r.citizenid = ?
        WHERE f.state = 'open' ORDER BY f.updated_at DESC, f.id DESC]], { a.citizenid })
    local out, departments = {}, mdt.directory.all()
    -- Search and count only eligible forms. A hidden title cannot even change the total.
    for _, row in ipairs(rows) do
        local dept = departments[row.department_id]
        if store.decode(row) and policy.eligible(a, row, dept) and
            (row.title .. ' ' .. dept.name .. ' ' .. dept.short .. ' ' .. row.description):lower():find(query, 1, true) then
            local result = card(row, dept)
            result.status, result.receipt = row.status, row.receipt
            out[#out + 1] = result
        end
    end
    return store.page(out, page, perPage)
end

local function form(a, data)
    local id = fields.number(data.id)
    if not id then return nil, 'bad_request' end
    local row = store.decode(MySQL.single.await([[SELECT f.id, f.title, f.description, f.version, f.updated_at, f.state,
        f.department_id, f.department_type, f.audience, f.questions, r.status, r.id AS receipt, r.version AS previous
        FROM blue_mdt_application_forms f LEFT JOIN blue_mdt_application_responses r
            ON r.form_id = f.id AND r.citizenid = ? WHERE f.id = ? AND f.state = 'open']], { a.citizenid, id }))
    local dept = row and mdt.directory.get(row.department_id)
    if not policy.eligible(a, row, dept) then return nil, 'not_found' end
    local result = card(row, dept)
    result.questions, result.status, result.receipt = row.questions, row.status, row.receipt
    result.previous = row.previous or 0
    return result
end

local function submit(a, data)
    local id, version = fields.number(data.id), fields.number(data.version)
    local previous = fields.number(data.previous == nil and 0 or data.previous, 0)
    if not id or not version or not previous then return nil, 'bad_request' end
    return store.lock(id, function()
        local row = store.form(id)
        local prior = MySQL.single.await([[SELECT id, version, status FROM blue_mdt_application_responses
            WHERE form_id = ? AND citizenid = ?]], { id, a.citizenid })
        if not policy.eligible(a, row, row and mdt.directory.get(row.department_id)) then return nil, 'not_found' end
        if row.version ~= version then return nil, 'stale' end
        if prior and prior.status ~= 'withdrawn' then return nil, 'already_applied' end
        if previous ~= (prior and prior.version or 0) then return nil, 'stale' end
        local snapshot = fields.snapshot(row.questions, data.answers)
        if not snapshot then return nil, 'invalid_answers' end
        local name = mdt.validate.text(a.name, 150) or a.citizenid
        local now, response = os.time(), nil
        if prior then
            -- Reapply only after the applicant has explicitly withdrawn and read
            -- the current version. A delayed retry cannot resurrect a withdrawal.
            local changed = MySQL.update.await([[UPDATE blue_mdt_application_responses SET form_version = ?,
                applicant_name = ?, title = ?, snapshot = ?, status = 'submitted', version = version + 1,
                submitted_at = ?, updated_at = ?, reviewer = NULL, message = '', staff_note = ''
                WHERE id = ? AND citizenid = ? AND version = ? AND status = 'withdrawn']],
                { version, name, row.title, json.encode(snapshot), now, now, prior.id, a.citizenid, previous })
            if changed ~= 1 then return nil, 'stale' end
            response = prior.id
        else
            response = MySQL.insert.await([[INSERT INTO blue_mdt_application_responses
                (form_id, form_version, citizenid, applicant_name, title, snapshot, submitted_at, updated_at, message, staff_note)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, '', '')]],
                { id, version, a.citizenid, name, row.title, json.encode(snapshot), now, now })
            if not response or response < 1 then return nil, 'transaction_failed' end
        end
        store.changed(a, row, 'submit', response, previous + 1)
        return { id = response, version = previous + 1, status = 'submitted' }
    end)
end

local function mine(a, data)
    local page, perPage = fields.page(data)
    if not page then return nil, 'bad_request' end
    local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_application_responses WHERE citizenid = ?', { a.citizenid })
    local rows = MySQL.query.await([[SELECT id, form_id, title, submitted_at, updated_at, status, version
        FROM blue_mdt_application_responses WHERE citizenid = ? ORDER BY submitted_at DESC, id DESC LIMIT ? OFFSET ?]],
        { a.citizenid, perPage, (page - 1) * perPage })
    local out = {}
    for i, row in ipairs(rows) do out[i] = store.summary(row) end
    return { rows = out, total = total, page = page, perPage = perPage }
end

local function receipt(a, data)
    local id = fields.number(data.id)
    if not id then return nil, 'bad_request' end
    local row = MySQL.single.await([[SELECT id, form_id, title, submitted_at, updated_at, status, version, snapshot, message
        FROM blue_mdt_application_responses WHERE id = ? AND citizenid = ?]], { id, a.citizenid })
    if not row then return nil, 'not_found' end
    return store.detail(row)
end

local function withdraw(a, data)
    local id, formId, version = fields.number(data.id), fields.number(data.form), fields.number(data.version)
    if not id or not formId or not version then return nil, 'bad_request' end
    return store.lock(formId, function()
        local definition = store.form(formId)
        local row = MySQL.single.await([[SELECT status, version FROM blue_mdt_application_responses
            WHERE id = ? AND form_id = ? AND citizenid = ?]], { id, formId, a.citizenid })
        if not definition or not row then return nil, 'not_found' end
        if row.version ~= version or not store.pending(row) then return nil, 'stale' end
        if not mdt.current(a) then return nil, 'session_changed' end
        local changed = MySQL.update.await([[UPDATE blue_mdt_application_responses SET status = 'withdrawn',
            updated_at = ?, version = version + 1 WHERE id = ? AND citizenid = ? AND version = ?]],
            { os.time(), id, a.citizenid, version })
        if changed ~= 1 then return nil, 'stale' end
        store.changed(a, definition, 'withdraw', id, version + 1)
        return true
    end)
end

mdt.callback('applications.list', { public = true, read = true, cost = 2, reason = 'Open forms matching the caller’s live job or roles.' },
    function(src, data) return public(src, data, available) end)
mdt.callback('applications.form', { public = true, read = true, reason = 'Only eligible open questions and the caller’s own status.' },
    function(src, data) return public(src, data, form) end)
mdt.callback('applications.submit', { public = true, cost = 4, maxBytes = 65536, reason = 'Submit validated answers for the signed-in character only.' },
    function(src, data) return public(src, data, submit) end)
mdt.callback('applications.mine', { public = true, read = true, reason = 'Only applications belonging to this character.' },
    function(src, data) return public(src, data, mine) end)
mdt.callback('applications.receipt', { public = true, read = true, reason = 'Caller-owned answers and published feedback only.' },
    function(src, data) return public(src, data, receipt) end)
mdt.callback('applications.withdraw', { public = true, cost = 2, reason = 'Withdraw a pending submission as its original applicant.' },
    function(src, data) return public(src, data, withdraw) end)
