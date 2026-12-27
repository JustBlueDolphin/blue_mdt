-- Made with AI. Only active employees of the owning service can administer a form.
local mdt = require 'server.mdt'
local policy = require 'modules.applications.policy'
local fields = require 'modules.applications.fields'
local store = require 'modules.applications.store'
local templates = json.decode(LoadResourceFile(GetCurrentResourceName(), 'modules/applications/templates.json'))
assert(type(templates) == 'table' and #templates > 0, 'Missing application templates')

local function present(row, can)
    local result = { id = row.id, title = row.title, description = row.description, version = row.version,
        state = row.state, updatedAt = row.updated_at, can = can }
    if can.read then result.pending, result.total = row.pending or 0, row.total or 0 end
    return result
end

mdt.callback('applications.manage', { perm = 'applications.view', read = true, cost = 2 }, function(a, data)
    local deptId, id = fields.number(data.department), fields.number(data.id)
    local page, perPage, query = fields.page(data)
    if not deptId or not page or (data.id ~= nil and not id) then return nil, 'bad_request' end
    local ctx = policy.staff(a, deptId)
    if not ctx or not (ctx.edit or ctx.read) then return nil, 'no_permission' end
    local result
    if id then
        local row = store.form(id)
        local can = policy.rights(ctx, row)
        if not can or not can.edit then return nil, 'not_found' end
        if data.check == true then
            if not policy.staff(a, deptId) then return nil, 'session_changed' end
            return { version = row.version }
        end
        local item = present(row, can)
        item.questions, item.audience, item.editors, item.viewers = row.questions, row.audience, row.editors, row.viewers
        result = { form = item }
    else
        local rows = MySQL.query.await([[SELECT f.id, f.title, f.description, f.state, f.version, f.updated_at, f.created_by,
            f.department_id, f.department_type, f.editors, f.viewers,
            (SELECT COUNT(*) FROM blue_mdt_application_responses r WHERE r.form_id = f.id AND r.status <> 'withdrawn') AS total,
            (SELECT COUNT(*) FROM blue_mdt_application_responses r WHERE r.form_id = f.id
                AND r.status IN ('submitted','reviewing')) AS pending
            FROM blue_mdt_application_forms f WHERE f.department_id = ? AND f.department_type = ?
            ORDER BY f.updated_at DESC, f.id DESC]], { deptId, ctx.dept.type })
        local out = {}
        for _, row in ipairs(rows) do
            local can = policy.rights(ctx, store.decode(row))
            if can and (can.edit or can.read) and row.title:lower():find(query, 1, true) then
                out[#out + 1] = present(row, can)
            end
        end
        result = store.page(out, page, perPage)
    end
    result.department, result.canCreate = policy.summary(ctx.dept), ctx.create
    if ctx.create or id then result.choices = policy.choices(ctx) end
    if ctx.create then result.templates = templates end
    if not policy.staff(a, deptId) then return nil, 'session_changed' end
    return result
end)

local function save(a, data, deptId, id, version)
    local row = id and store.form(id)
    local ctx = policy.staff(a, deptId)
    if not ctx then return nil, 'no_permission' end
    local can = policy.rights(ctx, row)
    if id then
        if not can or not can.edit then return nil, 'not_found' end
        if version ~= row.version then return nil, 'stale' end
    elseif not ctx.create then return nil, 'no_permission' end

    local _, allowed = policy.choices(ctx)
    local form = fields.definition(data, allowed)
    if not form then return nil, 'invalid_form' end
    if row and not can.control and (not fields.same(row.viewers, form.viewers)
        or not fields.same(row.editors, form.editors)) then return nil, 'no_permission' end
    if not policy.staff(a, deptId) then return nil, 'session_changed' end
    local now = os.time()
    if row then
        local changed = MySQL.update.await([[UPDATE blue_mdt_application_forms SET title = ?, description = ?,
            questions = ?, audience = ?, editors = ?, viewers = ?, version = version + 1, updated_by = ?, updated_at = ?
            WHERE id = ? AND department_id = ? AND department_type = ? AND version = ?]],
            { form.title, form.description, json.encode(form.questions), json.encode(form.audience),
              json.encode(form.editors), json.encode(form.viewers), a.citizenid, now, id, deptId, ctx.dept.type, version })
        if changed ~= 1 then return nil, 'stale' end
        local previous = { department_id = row.department_id, department_type = row.department_type,
            created_by = row.created_by, editors = row.editors, viewers = row.viewers }
        row.editors, row.viewers = form.editors, form.viewers
        store.changed(a, row, 'edit', nil, version + 1, previous)
        return { id = id, version = version + 1, state = row.state }
    end

    local created = MySQL.insert.await([[INSERT INTO blue_mdt_application_forms
        (department_id, department_type, title, description, questions, audience, editors, viewers,
            created_by, created_at, updated_by, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)]],
        { deptId, ctx.dept.type, form.title, form.description, json.encode(form.questions), json.encode(form.audience),
          json.encode(form.editors), json.encode(form.viewers), a.citizenid, now, a.citizenid, now })
    if not created or created < 1 then return nil, 'transaction_failed' end
    form.id, form.department_id, form.department_type, form.created_by = created, deptId, ctx.dept.type, a.citizenid
    store.changed(a, form, 'create', nil, 1)
    return { id = created, version = 1, state = 'draft' }
end

mdt.callback('applications.save', { perm = 'applications.edit', cost = 4, maxBytes = 65536 }, function(a, data)
    local deptId, id, version = fields.number(data.department), fields.number(data.id), fields.number(data.version)
    if not deptId or (data.id ~= nil and (not id or not version)) or (data.id == nil and data.version ~= nil) then
        return nil, 'bad_request'
    end
    return store.lock(id or 'create', function() return save(a, data, deptId, id, version) end)
end)

mdt.callback('applications.state', { perm = 'applications.edit', cost = 2 }, function(a, data)
    local deptId, id, version = fields.number(data.department), fields.number(data.id), fields.number(data.version)
    local target = mdt.validate.enum(data.state, { open = true, closed = true, delete = true })
    if not deptId or not id or not version or not target then return nil, 'bad_request' end
    return store.lock(id, function()
        local row = store.form(id)
        local ctx = policy.staff(a, deptId)
        if not ctx then return nil, 'no_permission' end
        local can = policy.rights(ctx, row)
        if not can or not can.edit then return nil, 'not_found' end
        if row.version ~= version then return nil, 'stale' end
        if target == 'delete' then
            if not can.control then return nil, 'no_permission' end
            if data.confirm ~= true or row.state == 'open' then return nil, 'close_first' end
            -- The resource migration grammar omits foreign keys. Both deletes
            -- are atomic and test the same version while holding the form lock.
            local ok = MySQL.transaction.await({
                { query = [[DELETE FROM blue_mdt_application_responses WHERE form_id = ? AND EXISTS
                    (SELECT 1 FROM blue_mdt_application_forms WHERE id = ? AND version = ?)]], values = { id, id, version } },
                { query = 'DELETE FROM blue_mdt_application_forms WHERE id = ? AND version = ?', values = { id, version } },
            })
            if not ok then return nil, 'transaction_failed' end
            if store.form(id) then return nil, 'stale' end
            store.changed(a, row, 'delete', nil, version)
            return true
        end
        if (target == 'open') == (row.state == 'open') then return nil, 'stale' end
        local changed = MySQL.update.await([[UPDATE blue_mdt_application_forms
            SET state = ?, version = version + 1, updated_by = ?, updated_at = ? WHERE id = ? AND version = ?]],
            { target, a.citizenid, os.time(), id, version })
        if changed ~= 1 then return nil, 'stale' end
        store.changed(a, row, target, nil, version + 1)
        return { id = id, state = target, version = version + 1 }
    end)
end)
