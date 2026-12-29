-- Cases group reports: assigned officers, priority, status and attachments (photo links). The summary is
-- the live document 'case.summary'. Evidence links are managed from the evidence side (evidence.lua).
local mdt = require 'server.mdt'
local common = require 'modules.records.common'

local validate = mdt.validate

local STATUSES <const> = { open = true, active = true, pending = true, closed = true, cold = true }
local PRIORITIES <const> = { low = true, normal = true, high = true, critical = true }
local OFFICER_ROLES <const> = { lead = true, assigned = true }
local CREATE_VISIBILITY <const> = { internal = true, restricted = true, sealed = true }
local MAX_OFFICERS <const> = 25
local MAX_ATTACHMENTS <const> = 30
local MAX_REPORTS <const> = 200

---@param id string
local function target(id) return { type = 'case', id = id } end

---@param id string
---@return table?
local function load(id)
    return MySQL.single.await([[SELECT id, number, title, status, priority, author, author_name AS authorName,
        UNIX_TIMESTAMP(closed_at) AS closed, UNIX_TIMESTAMP(created_at) AS created, UNIX_TIMESTAMP(updated_at) AS updated
        FROM blue_mdt_cases WHERE id = ?]], { id })
end

---@param row table
local function fields(row) return { title = row.title, status = row.status, priority = row.priority } end

---@param id string
---@return table[]
local function officersOf(id)
    return MySQL.query.await("SELECT citizenid, role FROM blue_mdt_cases_officers WHERE case_id = ? ORDER BY role = 'lead' DESC, citizenid", { id }) or {}
end

---@param id string
---@return table[]
local function attachmentsOf(id)
    return MySQL.query.await('SELECT id, url, label, added_by AS addedBy, UNIX_TIMESTAMP(added_at) AS at FROM blue_mdt_cases_attachments WHERE case_id = ? ORDER BY id', { id }) or {}
end

---Reads the case for a write, holding its record lock (and `other`'s, through lockMany), with cases.edit
---(or `perm`) checked on it; the checked mutation rechecks it before committing.
---@param a MdtActor
---@param data table
---@param perm string?
---@param fn fun(row: table): any, string?
---@param other table? one more record to lock, as { type, id }
local function write(a, data, perm, fn, other)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local function body()
        local row = load(id)
        if not row then return nil, 'not_found' end
        local ok, why = mdt.can(a, perm or 'cases.edit', target(id))
        if not ok then return nil, why end
        return fn(row)
    end
    if other then return mdt.records.lockMany({ { 'case', id }, other }, body) end
    return mdt.records.lock('case', id, body)
end

mdt.callback('records.cases.list', { read = true, perm = 'cases.view' }, function(a, data)
    local page = validate.page(data, 25)
    local query = validate.text(data.query, 64, true) or ''
    local status = validate.enum(data.status, STATUSES)
    local priority = validate.enum(data.priority, PRIORITIES)

    local where, params = { '1 = 1' }, {}
    if query ~= '' then
        where[#where + 1] = '(x.title LIKE ? OR x.number = ?)'
        params[#params + 1], params[#params + 2] = validate.like(query), validate.int(query:match('^#?(%d+)$'), 1) or 0
    end
    if status then where[#where + 1] = 'x.status = ?'; params[#params + 1] = status
    elseif not validate.bool(data.closed) then where[#where + 1] = "x.status <> 'closed'" end
    if priority then where[#where + 1] = 'x.priority = ?'; params[#params + 1] = priority end
    if validate.bool(data.mine) then
        where[#where + 1] = 'EXISTS (SELECT 1 FROM blue_mdt_cases_officers o WHERE o.case_id = x.id AND o.citizenid = ?)'
        params[#params + 1] = a.citizenid
    end

    local rows, total = common.page(a, {
        table = 'blue_mdt_cases', type = 'case', perm = 'cases.view', page = page,
        select = [[x.id, x.number, x.title, x.status, x.priority, x.author_name AS authorName,
            UNIX_TIMESTAMP(x.created_at) AS created, UNIX_TIMESTAMP(x.updated_at) AS updated]],
        where = table.concat(where, ' AND '), params = params,
        order = 'x.updated_at DESC, x.number DESC',
    })

    -- Lead officer and report count for the page, in two queries.
    if #rows > 0 then
        local ids, byId = {}, {}
        for i, row in ipairs(rows) do ids[i] = row.id; byId[row.id] = row; row.reports = 0 end
        for _, o in ipairs(MySQL.query.await("SELECT case_id, citizenid FROM blue_mdt_cases_officers WHERE case_id IN (?) AND role = 'lead'", { ids }) or {}) do
            if byId[o.case_id] then byId[o.case_id].lead = o.citizenid end
        end
        -- Count only the reports this reader can open, as in case detail. Filter all page links in one query.
        local policy, bindings = mdt.sqlFilter(a, 'reports.view', 'report', 'r')
        local args = { ids }
        for _, value in ipairs(bindings) do args[#args + 1] = value end
        -- Only the core policy is formatted in. All values are bound parameters.
        -- qbx-lint: disable-next-line security/sql-concatenation
        local counts = MySQL.query.await(([[SELECT l.case_id, COUNT(*) AS n FROM blue_mdt_cases_reports l
            JOIN blue_mdt_records r ON r.record_type = 'report' AND r.record_id = l.report_id
            WHERE l.case_id IN (?) AND %s GROUP BY l.case_id]]):format(policy), args) or {}
        for _, c in ipairs(counts) do
            if byId[c.case_id] then byId[c.case_id].reports = tonumber(c.n) or 0 end
        end
    end

    return validate.pageResult(rows, total, page)
end)

mdt.callback('records.cases.get', { read = true, perm = 'cases.view' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local ok, why = mdt.can(a, 'cases.view', target(id))
    if not ok then return nil, why end

    local row = load(id)
    if not row then return nil, 'not_found' end
    local filing = validate.bool(data.filing)
    row.officers = officersOf(id)
    if not filing then row.attachments = attachmentsOf(id) end
    row.reports = common.visible(a, 'reports.view', 'report', MySQL.query.await([[SELECT x.id, x.number, x.title, x.status, x.kind, UNIX_TIMESTAMP(x.created_at) AS created
        FROM blue_mdt_cases_reports l JOIN blue_mdt_reports x ON x.id = l.report_id WHERE l.case_id = ? ORDER BY x.number DESC LIMIT ?]], { id, MAX_REPORTS }) or {})
    row.evidence = common.visible(a, 'evidence.view', 'evidence', MySQL.query.await([[SELECT e.id, e.number, e.title, e.kind, e.status
        FROM blue_mdt_evidence_links l JOIN blue_mdt_evidence e ON e.id = l.evidence_id
        WHERE l.record_type = 'case' AND l.record_id = ? ORDER BY e.number LIMIT 100]], { id }) or {})

    -- Only readable reports contribute people. For filings, leave victims out
    -- before the limit so they cannot crowd witnesses out of the proposal.
    local ids = {}
    for i, report in ipairs(row.reports) do ids[i] = report.id end
    row.people = #ids == 0 and {} or mdt.filter(a, 'people.view', 'person', MySQL.query.await([[SELECT DISTINCT citizenid, role FROM blue_mdt_reports_people
        WHERE report_id IN (?) AND role <> 'officer' AND (? = 0 OR role <> 'victim')
        ORDER BY FIELD(role, 'suspect', 'victim', 'witness'), citizenid LIMIT 60]], { ids, filing and 1 or 0 }) or {}, 'citizenid')

    local env = mdt.records.envelope('case', id)
    if not env or not mdt.can(a, 'cases.view', env, { silent = true }) then return nil, 'restricted' end
    if filing then
        return { id = row.id, number = row.number, created = row.created, title = row.title, visibility = env.visibility,
            officers = row.officers, people = row.people, reports = row.reports, evidence = row.evidence }
    end

    local silent = { silent = true }
    row.visibility, row.tags, row.department = env.visibility, env.tags, common.department(env.department)
    row.can = {
        edit = (mdt.can(a, 'cases.edit', env, silent)),
        delete = (mdt.can(a, 'cases.delete', env, silent)),
        tags = common.canTag(a, 'cases', env),
    }
    row.author = nil
    return row
end)

mdt.callback('records.cases.create', { perm = 'cases.create' }, function(a, data)
    local title = validate.text(data.title, 160)
    if not title then return nil, 'bad_title' end
    local priority = data.priority == nil and 'normal' or validate.enum(data.priority, PRIORITIES)
    local visibility = data.visibility == nil and 'internal' or validate.enum(data.visibility, CREATE_VISIBILITY)
    if not priority or not visibility then return nil, 'bad_request' end

    local granting = mdt.granting(a, 'cases.create')
    local wanted = validate.int(data.department, 1)
    local department = (wanted and common.has(granting, wanted) and wanted) or (common.has(granting, a.primary) and a.primary) or granting[1]

    local id = common.newId()
    if not id then return nil, 'id_unavailable' end

    local ok, err = mdt.records.create(a, 'case', id, {
        { query = 'INSERT INTO blue_mdt_cases (id, title, priority, author, author_name) VALUES (?, ?, ?, ?, ?)', values = { id, title, priority, a.citizenid, a.name or '' } },
        { query = "INSERT INTO blue_mdt_cases_officers (case_id, citizenid, role) VALUES (?, ?, 'lead')", values = { id, a.citizenid } },
    }, { department = department, visibility = visibility })
    if not ok then return nil, err end

    mdt.revisions.save(a, 'case', id, { title = title, status = 'open', priority = priority }, { summary = 'Opened', force = true })
    common.changed('case', id, 'cases.view')
    return { id = id }
end)

mdt.callback('records.cases.update', { perm = 'cases.edit' }, function(a, data)
    return write(a, data, nil, function(row)
        local before = fields(row)
        local title = data.title == nil and row.title or validate.text(data.title, 160)
        local status = data.status == nil and row.status or validate.enum(data.status, STATUSES)
        local priority = data.priority == nil and row.priority or validate.enum(data.priority, PRIORITIES)
        if not title then return nil, 'bad_title' end
        if not status or not priority then return nil, 'bad_request' end

        local after = { title = title, status = status, priority = priority }
        if not mdt.audit.diff(before, after) then return true end

        local saved, err = mdt.records.update(a, 'case', row.id, {
            { query = "UPDATE blue_mdt_cases SET title = ?, status = ?, priority = ?, closed_at = IF(? = 'closed', COALESCE(closed_at, NOW()), NULL) WHERE id = ?",
                values = { title, status, priority, status, row.id } },
        })
        if not saved then return nil, err end

        common.history(a, 'case', row.id, 'cases.edit', before, after, status ~= row.status and ('Status: %s'):format(status) or 'Details changed', after)
        common.changed('case', row.id, 'cases.view')
        return true
    end)
end)

mdt.callback('records.cases.officers', { perm = 'cases.edit', maxBytes = 4096 }, function(a, data)
    if type(data.officers) ~= 'table' or #data.officers > MAX_OFFICERS then return nil, 'too_many' end
    local list, ids, leads = {}, {}, 0
    for _, entry in ipairs(data.officers) do
        local cid = type(entry) == 'table' and validate.citizenid(entry.citizenid)
        local role = type(entry) == 'table' and (entry.role == nil and 'assigned' or validate.enum(entry.role, OFFICER_ROLES))
        if not cid or not role then return nil, 'bad_request' end
        if not common.has(ids, cid) then
            ids[#ids + 1] = cid
            list[#list + 1] = { citizenid = cid, role = role }
            if role == 'lead' then leads = leads + 1 end
        end
    end
    if leads > 1 then return nil, 'one_lead' end

    return write(a, data, nil, function(row)
        local members, err = common.members(ids)
        if not members then return nil, err end
        for _, o in ipairs(list) do
            if not members[o.citizenid] then return nil, 'unknown_person' end
        end

        local function keys(rows)
            local out = {}
            for i, o in ipairs(rows) do out[i] = o.role .. ':' .. o.citizenid end
            table.sort(out)
            return out
        end
        local before = keys(officersOf(row.id))
        local statements = { { query = 'DELETE FROM blue_mdt_cases_officers WHERE case_id = ?', values = { row.id } } }
        if #list > 0 then
            local marks, values = {}, {}
            for i, o in ipairs(list) do
                marks[i] = '(?, ?, ?)'
                values[#values + 1], values[#values + 2], values[#values + 3] = row.id, o.citizenid, o.role
            end
            statements[2] = { query = 'INSERT INTO blue_mdt_cases_officers (case_id, citizenid, role) VALUES ' .. table.concat(marks, ', '), values = values }
        end

        local saved, failure = mdt.records.update(a, 'case', row.id, statements)
        if not saved then return nil, failure end

        common.history(a, 'case', row.id, 'cases.edit', { officers = before }, { officers = keys(list) }, 'Officers changed')
        common.changed('case', row.id, 'cases.view')
        return officersOf(row.id)
    end)
end)

-- Adds a report to the case or takes it out. The link belongs to the case: cases.edit on the case and
-- reports.view on the report (you can only group what you can see). It is not report content, so it is
-- allowed on submitted and approved reports. Both records stay locked through the commit, so the report
-- cannot be sealed away from the actor before the link lands.
mdt.callback('records.cases.link', { perm = 'cases.edit' }, function(a, data)
    local reportId = validate.id(data.reportId)
    local linked = data.linked ~= false
    if not reportId then return nil, 'bad_request' end

    return write(a, data, nil, function(row)
        local report = MySQL.single.await('SELECT id, number FROM blue_mdt_reports WHERE id = ?', { reportId })
        if not report then return nil, 'not_found' end
        local reportRef = { type = 'report', id = reportId }
        if not mdt.can(a, 'reports.view', reportRef) then return nil, 'restricted' end

        local statement = linked
            and { query = 'INSERT IGNORE INTO blue_mdt_cases_reports (case_id, report_id, added_by) VALUES (?, ?, ?)', values = { row.id, reportId, a.citizenid } }
            or { query = 'DELETE FROM blue_mdt_cases_reports WHERE case_id = ? AND report_id = ?', values = { row.id, reportId } }
        -- After the last await, under both locks: the report is still visible to the live actor, then
        -- presence and the cap. The core rechecks cases.edit on the case.
        local unchanged = false
        local saved, err = mdt.records.update(a, 'case', row.id, { statement }, { check = function(live)
            if not mdt.can(live, 'reports.view', reportRef, { silent = true }) then return false, 'restricted' end
            local present = MySQL.scalar.await('SELECT 1 FROM blue_mdt_cases_reports WHERE case_id = ? AND report_id = ?', { row.id, reportId }) ~= nil
            if present == linked then unchanged = true; return false, 'unchanged' end
            if linked and (tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_cases_reports WHERE case_id = ?', { row.id })) or 0) >= MAX_REPORTS then return false, 'too_many' end
            return true
        end })
        if unchanged then return true end
        if not saved then return nil, err end

        local before, after = { reports = {} }, { reports = {} }
        table.insert(linked and after.reports or before.reports, reportId)
        common.history(a, 'case', row.id, 'cases.edit', before, after, ('%s report #%d'):format(linked and 'Added' or 'Removed', report.number))
        common.changed('case', row.id, 'cases.view')
        common.changed('report', reportId, 'reports.view')
        return true
    end, { 'report', reportId })
end)

mdt.callback('records.cases.attach', { perm = 'cases.edit' }, function(a, data)
    local url = validate.imageUrl(data.url)
    local label = validate.text(data.label or '', 120, true)
    if not url then return nil, 'bad_url' end
    if not label then return nil, 'bad_request' end

    return write(a, data, nil, function(row)
        if (tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_cases_attachments WHERE case_id = ?', { row.id })) or 0) >= MAX_ATTACHMENTS then return nil, 'too_many' end
        local saved, err = mdt.records.update(a, 'case', row.id, {
            { query = "INSERT INTO blue_mdt_cases_attachments (case_id, url, label, added_by) VALUES (?, ?, NULLIF(?, ''), ?)", values = { row.id, url, label, a.citizenid } },
        })
        if not saved then return nil, err end
        common.history(a, 'case', row.id, 'cases.edit', { attachment = false }, { attachment = url }, 'Attachment added')
        common.changed('case', row.id, 'cases.view')
        return attachmentsOf(row.id)
    end)
end)

mdt.callback('records.cases.detach', { perm = 'cases.edit' }, function(a, data)
    local attachment = validate.int(data.attachment, 1)
    if not attachment then return nil, 'bad_request' end

    return write(a, data, nil, function(row)
        local url = MySQL.scalar.await('SELECT url FROM blue_mdt_cases_attachments WHERE id = ? AND case_id = ?', { attachment, row.id })
        if not url then return nil, 'not_found' end
        local saved, err = mdt.records.update(a, 'case', row.id, {
            { query = 'DELETE FROM blue_mdt_cases_attachments WHERE id = ? AND case_id = ?', values = { attachment, row.id } },
        })
        if not saved then return nil, err end
        common.history(a, 'case', row.id, 'cases.edit', { attachment = url }, { attachment = false }, 'Attachment removed')
        common.changed('case', row.id, 'cases.view')
        return attachmentsOf(row.id)
    end)
end)

mdt.callback('records.cases.delete', { perm = 'cases.delete' }, function(a, data)
    return write(a, data, 'cases.delete', function(row)
        local pushDeleted = common.deleting('case', row.id, 'cases.view')
        local ok, err = mdt.records.delete(a, 'case', row.id, {
            { query = 'DELETE FROM blue_mdt_cases WHERE id = ?', values = { row.id } },
            { query = 'DELETE FROM blue_mdt_cases_officers WHERE case_id = ?', values = { row.id } },
            { query = 'DELETE FROM blue_mdt_cases_reports WHERE case_id = ?', values = { row.id } },
            { query = 'DELETE FROM blue_mdt_cases_attachments WHERE case_id = ?', values = { row.id } },
            { query = "DELETE FROM blue_mdt_evidence_links WHERE record_type = 'case' AND record_id = ?", values = { row.id } },
        })
        if not ok then return nil, err end
        mdt.audit.log(a, { action = 'cases.delete', record = target(row.id), details = { number = row.number, title = row.title, status = row.status } })
        pushDeleted()
        return true
    end)
end)
