-- Made with AI. Queue, response and decision access are always scoped to the form.
local mdt = require 'server.mdt'
local fields = require 'modules.applications.fields'
local policy = require 'modules.applications.policy'
local store = require 'modules.applications.store'
local actions = { reviewing = true, accepted = true, declined = true }
local statuses = { submitted = true, reviewing = true, accepted = true, declined = true }

local function authorized(a, data, work)
    local deptId, formId = fields.number(data.department), fields.number(data.form)
    if not deptId or not formId then return nil, 'bad_request' end
    return store.lock(formId, function()
        local row = store.form(formId)
        local function access()
            local ctx = policy.staff(a, deptId)
            return policy.rights(ctx, row)
        end
        local can = access()
        if not can or not can.read then return nil, 'not_found' end
        return work(row, access)
    end)
end

mdt.callback('applications.queue', { perm = 'applications.responses', read = true, cost = 2 }, function(a, data)
    local page, perPage, query = fields.page(data)
    if not page or data.status ~= nil and not statuses[data.status] then return nil, 'bad_request' end
    return authorized(a, data, function(form, access)
        local where, params = " WHERE form_id = ? AND status <> 'withdrawn'", { form.id }
        if data.status then
            where = where .. ' AND status = ?'
            params[#params + 1] = data.status
        end
        if query ~= '' then
            where = where .. ' AND (LOWER(applicant_name) LIKE ? OR LOWER(citizenid) LIKE ?)'
            local like = mdt.validate.like(query)
            params[#params + 1], params[#params + 2] = like, like
        end
        local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_application_responses' .. where, params)
        params[#params + 1], params[#params + 2] = perPage, (page - 1) * perPage
        local rows = MySQL.query.await([[SELECT id, form_id, citizenid, applicant_name, title, submitted_at,
            updated_at, status, version FROM blue_mdt_application_responses]] .. where ..
            ' ORDER BY submitted_at DESC, id DESC LIMIT ? OFFSET ?', params)
        local can = access()
        if not can or not can.read then return nil, 'no_permission' end
        local out = {}
        for i, row in ipairs(rows) do
            local result = store.summary(row)
            result.citizenid, result.applicant = row.citizenid, row.applicant_name
            out[i] = result
        end
        return { title = form.title, rows = out, total = total, page = page, perPage = perPage }
    end)
end)

local function response(form, id)
    return MySQL.single.await([[SELECT * FROM blue_mdt_application_responses
        WHERE id = ? AND form_id = ? AND status <> 'withdrawn']], { id, form.id })
end

mdt.callback('applications.response', { perm = 'applications.responses', read = true }, function(a, data)
    local id = fields.number(data.id)
    if not id then return nil, 'bad_request' end
    return authorized(a, data, function(form, access)
        local row = response(form, id)
        local can = access()
        if not row or not can or not can.read then return nil, 'not_found' end
        if data.check == true then return { version = row.version } end
        local result = store.detail(row)
        result.citizenid, result.applicant = row.citizenid, row.applicant_name
        result.canReview = can.review and row.citizenid ~= a.citizenid and store.pending(row)
        if can.review and row.citizenid ~= a.citizenid then result.note = row.staff_note end
        mdt.audit.log(a, { action = 'applications.read', record = { type = 'application_form', id = form.id },
            details = { response = id, version = row.version } })
        return result
    end)
end)

mdt.callback('applications.review', { perm = 'applications.review', cost = 2 }, function(a, data)
    local id, version = fields.number(data.id), fields.number(data.version)
    local action = mdt.validate.enum(data.status, actions)
    local message = fields.text(data.message, 1000, true, true)
    local note = fields.text(data.note, 1000, true, true)
    if not id or not version or not action or not message or not note then return nil, 'bad_request' end
    return authorized(a, data, function(form, access)
        local row = response(form, id)
        local can = access()
        if not can or not can.review then return nil, 'no_permission' end
        if not row then return nil, 'not_found' end
        if row.citizenid == a.citizenid then return nil, 'self_review' end
        if row.version ~= version or not store.pending(row) then return nil, 'stale' end
        local changed = MySQL.update.await([[UPDATE blue_mdt_application_responses SET status = ?, version = version + 1,
            reviewer = ?, message = ?, staff_note = ?, updated_at = ? WHERE id = ? AND form_id = ? AND version = ?]],
            { action, a.citizenid, message, note, os.time(), id, form.id, version })
        if changed ~= 1 then return nil, 'stale' end
        store.changed(a, form, action, id, version + 1)
        local src = mdt.sourceOf(row.citizenid)
        if src then mdt.push(src, 'applications.changed', {}) end
        return { id = id, status = action, version = version + 1 }
    end)
end)
