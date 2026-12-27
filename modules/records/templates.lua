-- Fixed, department-scoped slots. A template is always plain text. No document
-- import, HTML, reference hydration or client-selected source record.
local mdt = require 'server.mdt'
local v = mdt.validate
-- The server and browser use the same starter text. Sorting is a display preference only:
-- an existing department slot always wins, even if its job or short code has changed.
local catalogue = json.decode(LoadResourceFile(GetCurrentResourceName(), 'modules/records/templates.json'))
local slots, keys = catalogue.templates, {}
for _, slot in ipairs(slots) do
    assert(not keys[slot.key], 'duplicate report template ' .. slot.key)
    keys[slot.key] = { key = slot.key, name = slot.name, body = table.concat(slot.lines, '\n') }
end

local function recommendations(a, dept)
    local aliases = catalogue.aliases[dept.type] or {}
    local job = dept.jobs[a.job] and a.job or ''
    local profile = aliases[job] or aliases[dept.short:lower()] or dept.type
    return catalogue.priorities[profile] or catalogue.priorities.civil
end

mdt.permission('report_templates.view', 'Use report templates', 'Read approved wording for this department.', { category = 'Records', default = { police = 0, doj = 0 } })
mdt.permission('report_templates.create', 'Set report wording', 'Customise a standard template for the first time.', { category = 'Records', default = { police = 3, doj = 1 } })
mdt.permission('report_templates.edit', 'Manage report templates', 'Revise department wording.', { category = 'Records', default = { police = 3, doj = 1 } })
mdt.record('report_template', { label = 'Report template', permission = 'report_templates', info = function() return {} end })

local function slotId(a, key) return tostring(a.primary) .. ':' .. key end

mdt.callback('records.templates', { perm = 'report_templates.view', read = true }, function(a)
    local dept = a.primary and mdt.directory.get(a.primary)
    if not dept or not mdt.can(a, 'reports.view') then return nil, 'no_permission' end
    local ids, custom, result = {}, {}, {}
    for _, slot in ipairs(slots) do ids[#ids + 1] = slotId(a, slot.key) end
    local rows = MySQL.query.await('SELECT id,body,version FROM blue_mdt_report_templates WHERE id IN (?)', { ids }) or {}
    for _, row in ipairs(mdt.filter(a, 'report_templates.view', 'report_template', rows)) do custom[row.id] = row end
    local added, silent = {}, { silent = true }
    local create = mdt.can(a, 'report_templates.create', nil, silent)
    local function add(key, suggested)
        if added[key] then return end
        added[key] = true
        local slot, row = keys[key], custom[slotId(a, key)]
        local ref = row and { type = 'report_template', id = row.id } or nil
        result[#result + 1] = { key = key, name = slot.name, body = row and row.body or slot.body, version = row and row.version or 0,
            suggested = suggested, manage = mdt.can(a, 'report_templates.edit', ref, silent) and (row ~= nil or create) }
    end
    for _, key in ipairs(recommendations(a, dept)) do add(key, true) end
    for _, slot in ipairs(slots) do add(slot.key, false) end
    if not mdt.can(a, 'reports.view') or not mdt.can(a, 'report_templates.view') then return nil, 'no_permission' end
    return result
end)

mdt.callback('records.saveTemplate', { perm = 'report_templates.edit', maxBytes = 12000 }, function(a, data)
    if data.department ~= nil and data.department ~= a.primary then return nil, 'no_permission' end
    local key, version = v.enum(data.key, keys), v.int(data.version, 0, 2147483646)
    local body = v.text(data.body, 2001)
    if not a.primary or not key or not version or not body or utf8.len(body) > 2000 then return nil, 'bad_request' end
    local id = slotId(a, key)
    return mdt.records.lock('report_template', id, function()
        local current = mdt.records.envelope('report_template', id)
        if not mdt.can(a, 'reports.view') or not mdt.can(a, 'report_templates.view', current)
            or not mdt.can(a, 'report_templates.edit', current) then return nil, 'no_permission' end
        local last = MySQL.scalar.await('SELECT version FROM blue_mdt_report_templates WHERE id=?', { id })
        if (last or 0) ~= version or (current ~= nil) ~= (version > 0) then return nil, 'stale' end
        -- The core checks report_templates.create on the new owning envelope under this lock.
        -- Subsequent edits require only report_templates.edit on the saved record.
        local change = current and mdt.records.update or mdt.records.create
        local statement = current and { query = 'UPDATE blue_mdt_report_templates SET body=?,version=version+1 WHERE id=?', values = { body, id } }
            or { query = 'INSERT INTO blue_mdt_report_templates (id,body) VALUES (?,?)', values = { id, body } }
        local ok, err = change(a, 'report_template', id, { statement }, { check = function(live, env)
            return mdt.can(live, 'reports.view') and mdt.can(live, 'report_templates.view', env)
                and mdt.can(live, 'report_templates.edit', env), 'no_permission'
        end })
        if not ok then return nil, err end
        mdt.revisions.save(a, 'report_template', id, { body = body }, { summary = 'Template updated' })
        mdt.audit.log(a, { action = 'reports.template', record = { type = 'report_template', id = id } })
        return { version = version + 1, body = body }
    end)
end)
