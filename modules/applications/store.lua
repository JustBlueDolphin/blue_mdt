-- Made with AI. A form and its responses share a lock, including closure, deletion and reviewer changes.
local mdt = require 'server.mdt'
local policy = require 'modules.applications.policy'
local store = {}

function store.decode(row)
    if not row then return end
    for _, name in ipairs({ 'audience', 'editors', 'viewers', 'questions' }) do
        if row[name] ~= nil then
            row[name] = mdt.validate.json(row[name])
            if type(row[name]) ~= 'table' then return end
        end
    end
    return row
end

function store.form(id)
    return store.decode(MySQL.single.await('SELECT * FROM blue_mdt_application_forms WHERE id = ?', { id }))
end

function store.lock(id, fn)
    return mdt.records.lockMany({ { 'application_form', id }, { 'management_scope', 'all' } }, fn)
end

function store.changed(a, form, action, response, version, previous)
    -- In-flight reads must restart if a submission disappears or its access changes.
    mdt.records.forget('application_form', form.id)
    -- Audit identifiers and actions only. The Management audit must not reveal an
    -- applicant's answers, staff notes, audience, role criteria or decision text.
    mdt.audit.log(a, { action = 'applications.' .. action, record = { type = 'application_form', id = form.id },
        details = { department = form.department_id, response = response, version = version } })
    mdt.broadcast('applications.changed', {}, function(viewer)
        local ctx = policy.staff(viewer, form.department_id)
        local rights = policy.rights(ctx, form)
        if rights and (rights.read or (not response and rights.edit)) then return true end
        -- A removed viewer might still have the form open. Send only the empty
        -- invalidation, never its name, identifier, action or the applicant.
        local before = previous and policy.rights(ctx, previous)
        return before and (before.read or before.edit)
    end)
end

function store.page(rows, page, perPage)
    local out = {}
    for i = (page - 1) * perPage + 1, math.min(#rows, page * perPage) do out[#out + 1] = rows[i] end
    return { page = page, perPage = perPage, total = #rows, rows = out }
end

function store.summary(row)
    return {
        id = row.id, form = row.form_id, title = row.title, submittedAt = row.submitted_at,
        updatedAt = row.updated_at, status = row.status, version = row.version,
    }
end

function store.detail(row)
    local out = store.summary(row)
    out.answers = mdt.validate.json(row.snapshot, {})
    out.message = row.message
    return out
end

function store.pending(row)
    return row.status == 'submitted' or row.status == 'reviewing'
end

return store
