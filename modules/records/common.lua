-- Helpers shared by reports, cases and evidence: ids, the report content guard, paginated policy SQL,
-- people checks, the penal code read and change pushes. Record writes serialize on mdt.records.lock.
local mdt = require 'server.mdt'

local validate = mdt.validate

local common = {}

---A server-chosen record id (MariaDB UUID), validated like any id.
---@return string?
function common.newId()
    return validate.id(MySQL.scalar.await('SELECT UUID()'))
end

-- Police reports have two editable stages. Other owners retain the submission and approval locks.
-- Keep old review stamps and stored values intact until an editor explicitly changes the stage.
local POLICE_STATUS <const> = { submitted = 'draft', returned = 'draft', approved = 'published' }

---Use the report's owner even when the viewer has access through a different department.
---@param status string
---@param department integer?
---@return string status
---@return boolean direct
function common.reportState(status, department)
    local owner = department and mdt.directory.get(department)
    local direct = owner ~= nil and owner.type == 'police'
    return direct and POLICE_STATUS[status] or status, direct
end

-- SQL equivalent for filters and counts before paging. x is the report and r is its access envelope.
common.directReportSQL = [[EXISTS (SELECT 1 FROM blue_mdt_departments owner_dept
    WHERE owner_dept.id = r.department_id AND owner_dept.type = 'police')]]
common.reportStatusSQL = '(CASE WHEN ' .. common.directReportSQL .. [[ THEN CASE x.status
    WHEN 'approved' THEN 'published' WHEN 'submitted' THEN 'draft' WHEN 'returned' THEN 'draft'
    ELSE x.status END ELSE x.status END)]]

---Reports this viewer can approve. The caller also applies the normal reports.view policy.
function common.reviewable(a)
    local policy, values = mdt.sqlFilter(a, 'reports.approve', 'report', 'r')
    table.insert(values, 1, a.citizenid)
    return "x.status = 'submitted' AND NOT " .. common.directReportSQL .. " AND x.author <> ? AND (" .. policy .. ")", values
end

---@param status string?
---@param direct boolean
---@return boolean
function common.reportOpen(status, direct)
    return status == 'draft' or status == (direct and 'published' or 'returned')
end

---Reread the status inside the checked mutation, or while checking live document and link rights.
function common.liveReport(id, env)
    local status = MySQL.scalar.await('SELECT status FROM blue_mdt_reports WHERE id = ?', { id })
    if not status then return end
    env = env or mdt.records.envelope('report', id)
    if env then return common.reportState(status, env.department) end
end

---The one guard for every report content change. Reads the live status.
---@param id string
---@param env table?
---@return boolean ok
---@return string? error
function common.reportContent(id, env)
    local status, direct = common.liveReport(id, env)
    if not status then return false, 'not_found' end
    if not common.reportOpen(status, direct) then return false, 'report_locked' end
    return true
end

---Whether the viewer may change the record's tags, as records.setTags decides: edit, access, and seal while sealed.
---@param a MdtActor
---@param perm string the type's permission resource ('reports')
---@param env table the record's envelope
---@return boolean
function common.canTag(a, perm, env)
    local silent = { silent = true }
    return (mdt.can(a, perm .. '.edit', env, silent)) and (mdt.can(a, perm .. '.access', env, silent))
        and (env.visibility ~= 'sealed' or (mdt.can(a, perm .. '.seal', env, silent))) or false
end

---@param list any[]
---@param value any
---@return boolean
function common.has(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

---The street at a position the server read. Only the player's own game knows names: nil without an answer in
---1.5 seconds.
---@param src integer
---@param at { x: number, y: number, z: number }
---@return string?
function common.street(src, at)
    local done, answered = promise.new(), false
    local function answer(name)
        if not answered then answered = true; done:resolve(name or false) end
    end
    SetTimeout(1500, answer)
    if not pcall(lib.callback, 'blue_mdt:records.street', src, answer, at.x, at.y, at.z) then answer() end
    return validate.text(Citizen.Await(done), 160)
end

---Unix seconds from an untrusted value, within a sane range (2000..2100), or nil.
---@param value any
---@return integer?
function common.time(value)
    return validate.int(value, 946684800, 4102444800)
end

---The citizenids in `ids` that are real characters. One query.
---@param ids string[]
---@return table<string, true>
function common.existing(ids)
    local out = {}
    if #ids == 0 then return out end
    for _, row in ipairs(MySQL.query.await('SELECT citizenid FROM players WHERE citizenid IN (?)', { ids }) or {}) do
        out[row.citizenid] = true
    end
    return out
end

---The citizenids in `ids` that belong to an MDT department (officers, DOJ, EMS...). One batch.
---@param ids string[]
---@return table<string, MdtMemberEntry>? members
---@return string? error
function common.members(ids)
    if #ids == 0 then return {} end
    local batch, err = mdt.members.batch(ids)
    if err then return nil, err end
    local out = {}
    for cid, member in pairs(batch) do
        if #member.memberships > 0 then out[cid] = member end
    end
    return out
end

---Pages a record table under the viewer's exact access policy. The SAME predicate counts and pages.
---@param a MdtActor
---@param spec { table: string, type: string, perm: string, select: string, where: string, params: any[], order: string, page: MdtPage }
---@return table[] rows
---@return integer total
function common.page(a, spec)
    local policy, policyParams = mdt.sqlFilter(a, spec.perm, spec.type, 'r')
    local base = (' FROM %s x JOIN blue_mdt_records r ON r.record_type = ? AND r.record_id = x.id WHERE (%s) AND %s'):format(spec.table, spec.where, policy)
    local params = { spec.type }
    for _, v in ipairs(spec.params) do params[#params + 1] = v end
    for _, v in ipairs(policyParams) do params[#params + 1] = v end

    local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
    local paged = {}
    for i, v in ipairs(params) do paged[i] = v end
    paged[#paged + 1] = spec.page.perPage
    paged[#paged + 1] = spec.page.offset

    -- Only fixed fragments (table constants, mdt.sqlFilter) are formatted in; every value is a ? parameter.
    -- qbx-lint: disable-next-line security/sql-concatenation
    local rows = MySQL.query.await(('SELECT %s, r.department_id AS department_id%s ORDER BY %s LIMIT ? OFFSET ?'):format(spec.select, base, spec.order), paged) or {}
    -- Audits guarded rows actually returned and drops anything whose policy moved since the query.
    rows = mdt.filter(a, spec.perm, spec.type, rows)

    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    local envelopes = #ids > 0 and mdt.records.envelopes(spec.type, ids) or {}
    for _, row in ipairs(rows) do
        local env = envelopes[row.id]
        row.visibility = env and env.visibility or 'internal'
        row.tags = env and env.tags or {}
        if spec.type == 'report' then row.status, row.direct = common.reportState(row.status, row.department_id) end
        row.department = common.department(row.department_id)
        row.department_id = nil
    end

    return rows, total
end

---A department as list rows show it.
---@param id integer?
---@return table?
function common.department(id)
    local dept = id and mdt.directory.get(id)
    return dept and { id = dept.id, short = dept.short, colour = dept.colour } or nil
end

---The record's ids the viewer may see, for linked lists. One batch.
---@param a MdtActor
---@param perm string
---@param recordType string
---@param rows table[]
---@return table[]
function common.visible(a, perm, recordType, rows)
    if #rows == 0 then return rows end
    rows = mdt.filter(a, perm, recordType, rows)
    if recordType == 'report' and #rows > 0 then
        -- The policy filter has already batched and cached these envelopes.
        local ids = {}
        for i, row in ipairs(rows) do ids[i] = row.id end
        local envelopes = mdt.records.envelopes(recordType, ids)
        for _, row in ipairs(rows) do
            local env = envelopes[row.id]
            row.status, row.direct = common.reportState(row.status, env and env.department)
        end
    end
    return rows
end

---Pushes "this record changed" to open MDTs whose viewer may read this record. Ids only: pages reload.
---@param recordType 'report'|'case'|'evidence'
---@param id string
---@param perm string the type's view permission
function common.changed(recordType, id, perm)
    -- One envelope read, then a synchronous loop: the envelope cannot go stale while the filter runs.
    local env = mdt.records.envelope(recordType, id)
    if not env then return end
    mdt.broadcast('records.changed', { type = recordType, id = id }, function(viewer)
        return (mdt.can(viewer, perm, env, { silent = true }))
    end)
end

---Before a delete: the open MDTs whose viewer may read the record now (it has no envelope afterwards).
---Returns the function that pushes the deletion to exactly those viewers.
---@param recordType 'report'|'case'|'evidence'
---@param id string
---@param perm string the type's view permission
---@return fun()
function common.deleting(recordType, id, perm)
    -- Captured actors, not sources: a character replaced while the delete awaits gets nothing (review 3 N1).
    local readers = mdt.readers(recordType, id)
    return function() mdt.pushActors(readers, 'records.changed', { type = recordType, id = id }) end
end

---Saves a revision and an audit entry when the editable fields changed.
---@param a MdtActor
---@param recordType string
---@param id string
---@param action string audit action
---@param before table?
---@param after table
---@param summary string
---@param snapshot table? the record's full editable fields, kept with the revision
function common.history(a, recordType, id, action, before, after, summary, snapshot)
    local changes = mdt.audit.diff(before or {}, after)
    if not changes then return end
    mdt.revisions.save(a, recordType, id, snapshot, { summary = summary, changes = changes })
    mdt.audit.log(a, { action = action, record = { type = recordType, id = id }, details = changes })
end

-- The penal code is module F's table. It is read only while legislation is loaded, inside pcall.
local CURRENT <const> = 'effective_at <= NOW() AND (repealed_at IS NULL OR repealed_at > NOW())'
local CHARGE_CLASSES <const> = { felony = true, misdemeanor = true, infraction = true }

---@return boolean
function common.penalCode()
    return mdt.loaded('legislation')
end

---Searches current charges by code or title.
---@param query string
---@param limit integer
---@return table[]? rows
---@return string? error
function common.searchCharges(query, limit, favourites)
    if not common.penalCode() then return nil, 'penal_code_unavailable' end
    local like = validate.like(query)
    local match = favourites and 'id IN (?)' or '(code LIKE ? OR title LIKE ?)'
    local params = favourites and { favourites, limit } or { like, like, limit }
    local ok, rows = pcall(MySQL.query.await, ('SELECT id, code, title, class, fine, jail_months, points FROM blue_mdt_legislation_charges WHERE %s AND %s ORDER BY code LIMIT ?'):format(CURRENT, match), params)
    if not ok then return nil, 'penal_code_unavailable' end
    return rows or {}
end

---Current charges by id, as copies ready to store. Fails if any id is not current.
---@param ids string[]
---@return table<string, table>? charges
---@return string? error
function common.charges(ids)
    if #ids == 0 then return {} end
    if not common.penalCode() then return nil, 'penal_code_unavailable' end
    local ok, rows = pcall(MySQL.query.await, ('SELECT id, code, title, class, fine, jail_months, points FROM blue_mdt_legislation_charges WHERE id IN (?) AND %s'):format(CURRENT), { ids })
    if not ok then return nil, 'penal_code_unavailable' end
    local out = {}
    for _, row in ipairs(rows or {}) do
        local copy = {
            id = validate.id(row.id),
            code = validate.text(row.code, 24),
            title = validate.text(row.title, 160),
            class = CHARGE_CLASSES[row.class] and row.class or nil,
            fine = validate.int(row.fine, 0, 100000000),
            jail = validate.int(row.jail_months, 0, 100000),
            points = validate.int(row.points, 0, 10000),
        }
        if copy.id and copy.code and copy.title and copy.class and copy.fine and copy.jail and copy.points then out[copy.id] = copy end
    end
    for _, id in ipairs(ids) do
        if not out[id] then return nil, 'charge_unavailable' end
    end
    return out
end

return common
