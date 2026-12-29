-- Evidence: details, photos, links to reports and cases, lockers and the append-only chain of custody.
-- Notes are the live document 'evidence.notes'. Custody rows are only ever inserted: every transfer,
-- release and destruction records from, to, when, who and why.
local mdt = require 'server.mdt'
local common = require 'modules.records.common'

local validate = mdt.validate

local KINDS <const> = { weapon = true, drug = true, document = true, digital = true, clothing = true, vehicle_part = true, biological = true, money = true, photo = true, other = true }
local STATUSES <const> = { held = true, released = true, destroyed = true }
local CREATE_VISIBILITY <const> = { internal = true, restricted = true, sealed = true }
local ACTIONS <const> = { transfer = 'held', release = 'released', destroy = 'destroyed' }
-- Records evidence can be linked to, and the permission resource of each.
local LINKS <const> = { report = { perm = 'reports', table = 'blue_mdt_reports', label = 'report' }, case = { perm = 'cases', table = 'blue_mdt_cases', label = 'case' } }
local MAX_PHOTOS <const> = 24
local MAX_LINKS <const> = 50
-- Custody steps per page: the newest page comes with the item, older ones through records.evidence.custody.
local CUSTODY_PAGE <const> = 50

---@param id string
local function target(id) return { type = 'evidence', id = id } end

---@param id string
---@return table?
local function load(id)
    -- Read the holder and the step that put it there in one snapshot, even if a
    -- transfer commits while the rest of the detail page is loading.
    return MySQL.single.await([[SELECT id, number, title, kind, serial, location, status, holder_type AS holderType, holder_id AS holderId,
        holder_name AS holderName, author, author_name AS authorName, UNIX_TIMESTAMP(collected_at) AS collected,
        (SELECT MAX(c.id) FROM blue_mdt_evidence_custody c WHERE c.evidence_id = blue_mdt_evidence.id) AS custodyStep,
        UNIX_TIMESTAMP(created_at) AS created, UNIX_TIMESTAMP(updated_at) AS updated FROM blue_mdt_evidence WHERE id = ?]], { id })
end

---@param row table
local function fields(row)
    return { title = row.title, kind = row.kind, serial = row.serial or '', location = row.location or '', collected = row.collected or 0 }
end

---@param id string
---@return table[]
local function photosOf(id)
    return MySQL.query.await('SELECT id, url, label, UNIX_TIMESTAMP(added_at) AS at FROM blue_mdt_evidence_photos WHERE evidence_id = ? ORDER BY id', { id }) or {}
end

---@param id integer
---@return table?
local function locker(id)
    return MySQL.single.await('SELECT id, name, department_id, location, active FROM blue_mdt_evidence_lockers WHERE id = ?', { id })
end

---Resolves a custody holder from untrusted input: an MDT member or an active locker.
---@param to any
---@return { type: string, id: string, name: string }? holder
---@return string? error
local function holder(to)
    if type(to) ~= 'table' then return nil, 'bad_request' end
    if to.type == 'officer' then
        local cid = validate.citizenid(to.id)
        if not cid then return nil, 'bad_request' end
        local members, err = common.members({ cid })
        if not members then return nil, err end
        local member = members[cid]
        if not member then return nil, 'unknown_person' end
        return { type = 'officer', id = cid, name = member.name }
    elseif to.type == 'locker' then
        local id = validate.int(to.id, 1)
        local row = id and locker(id)
        if not row or row.active ~= 1 and row.active ~= true then return nil, 'unknown_locker' end
        return { type = 'locker', id = tostring(row.id), name = row.name }
    end
    return nil, 'bad_request'
end

---Reads the evidence for a write, holding its record lock (and the locks of `others`, through lockMany),
---with `perm` checked on it (the checked mutation rechecks it before committing).
---@param a MdtActor
---@param data table
---@param perm string
---@param fn fun(row: table): any, string?
---@param others table[]? more records to lock, as { type, id }
local function write(a, data, perm, fn, others)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local function body()
        local row = load(id)
        if not row then return nil, 'not_found' end
        local ok, why = mdt.can(a, perm, target(id))
        if not ok then return nil, why end
        return fn(row)
    end
    if not others then return mdt.records.lock('evidence', id, body) end
    local locks = { { 'evidence', id } }
    for _, r in ipairs(others) do locks[#locks + 1] = r end
    return mdt.records.lockMany(locks, body)
end

---Ids of the reports the evidence is linked to.
---@param id string
---@return string[]
local function linkedReports(id)
    local out = {}
    for _, r in ipairs(MySQL.query.await("SELECT record_id FROM blue_mdt_evidence_links WHERE evidence_id = ? AND record_type = 'report'", { id }) or {}) do
        out[#out + 1] = r.record_id
    end
    return out
end

---One page of the chain, newest first in SQL and returned oldest first, with whether older steps exist.
---@param id string
---@param before integer only steps with a lower id (the cursor)
---@return table[] rows
---@return boolean more
local function custodyPage(id, before)
    local rows = MySQL.query.await([[SELECT id, action, from_type AS fromType, from_id AS fromId, from_name AS fromName, to_type AS toType, to_id AS toId,
        to_name AS toName, by_cid AS byCid, by_name AS byName, reason, UNIX_TIMESTAMP(at) AS at
        FROM blue_mdt_evidence_custody WHERE evidence_id = ? AND id < ? ORDER BY id DESC LIMIT ?]], { id, before, CUSTODY_PAGE + 1 }) or {}
    local more = #rows > CUSTODY_PAGE
    local out = {}
    for i = math.min(#rows, CUSTODY_PAGE), 1, -1 do out[#out + 1] = rows[i] end
    return out, more
end

---The custody row statement. Never an UPDATE or DELETE: the chain is append-only.
local function custody(evidenceId, action, from, to, a, reason)
    return {
        query = [[INSERT INTO blue_mdt_evidence_custody (evidence_id, action, from_type, from_id, from_name, to_type, to_id, to_name, by_cid, by_name, reason)
            VALUES (?, ?, NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), ?, ?, NULLIF(?, ''))]],
        values = { evidenceId, action, from.type or '', from.id or '', from.name or '', to.type or '', to.id or '', to.name or '', a.citizenid, a.name or '', reason or '' },
    }
end

mdt.callback('records.evidence.list', { read = true, perm = 'evidence.view' }, function(a, data)
    local page = validate.page(data, 25)
    local query = validate.text(data.query, 64, true) or ''
    local kind = validate.enum(data.kind, KINDS)
    local status = validate.enum(data.status, STATUSES)
    local lockerId = data.locker ~= nil and validate.int(data.locker, 1) or nil

    local where, params = { '1 = 1' }, {}
    if query ~= '' then
        local like = validate.like(query)
        where[#where + 1] = '(x.title LIKE ? OR x.serial LIKE ? OR x.number = ?)'
        params[#params + 1], params[#params + 2], params[#params + 3] = like, like, validate.int(query:match('^#?(%d+)$'), 1) or 0
    end
    if kind then where[#where + 1] = 'x.kind = ?'; params[#params + 1] = kind end
    if status then where[#where + 1] = 'x.status = ?'; params[#params + 1] = status end
    if validate.bool(data.mine) then
        where[#where + 1] = "x.holder_type = 'officer' AND x.holder_id = ?"; params[#params + 1] = a.citizenid
    elseif lockerId then
        where[#where + 1] = "x.holder_type = 'locker' AND x.holder_id = ?"; params[#params + 1] = tostring(lockerId)
    end

    local rows, total = common.page(a, {
        table = 'blue_mdt_evidence', type = 'evidence', perm = 'evidence.view', page = page,
        select = [[x.id, x.number, x.title, x.kind, x.serial, x.status, x.holder_type AS holderType, x.holder_id AS holderId, x.holder_name AS holderName,
            UNIX_TIMESTAMP(x.collected_at) AS collected, UNIX_TIMESTAMP(x.updated_at) AS updated]],
        where = table.concat(where, ' AND '), params = params, order = 'x.updated_at DESC, x.number DESC',
    })
    return validate.pageResult(rows, total, page)
end)

mdt.callback('records.evidence.get', { read = true, perm = 'evidence.view' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local ok, why = mdt.can(a, 'evidence.view', target(id))
    if not ok then return nil, why end

    local row = load(id)
    if not row then return nil, 'not_found' end
    row.photos = photosOf(id)
    row.custodyStep = tonumber(row.custodyStep) or 0
    row.custody, row.custodyMore = custodyPage(id, row.custodyStep + 1)
    row.custodyTotal = tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_evidence_custody WHERE evidence_id = ? AND id <= ?', { id, row.custodyStep })) or #row.custody
    row.reports = common.visible(a, 'reports.view', 'report', MySQL.query.await([[SELECT x.id, x.number, x.title, x.status
        FROM blue_mdt_evidence_links l JOIN blue_mdt_reports x ON x.id = l.record_id WHERE l.evidence_id = ? AND l.record_type = 'report' ORDER BY x.number DESC]], { id }) or {})
    row.cases = common.visible(a, 'cases.view', 'case', MySQL.query.await([[SELECT x.id, x.number, x.title, x.status
        FROM blue_mdt_evidence_links l JOIN blue_mdt_cases x ON x.id = l.record_id WHERE l.evidence_id = ? AND l.record_type = 'case' ORDER BY x.number DESC]], { id }) or {})

    local env = mdt.records.envelope('evidence', id)
    if not env or not mdt.can(a, 'evidence.view', env, { silent = true }) then return nil, 'restricted' end

    local silent = { silent = true }
    row.visibility, row.tags, row.department = env.visibility, env.tags, common.department(env.department)
    row.can = {
        edit = (mdt.can(a, 'evidence.edit', env, silent)),
        transfer = row.status == 'held' and row.custodyStep > 0 and (mdt.can(a, 'evidence.transfer', env, silent)),
        delete = (mdt.can(a, 'evidence.delete', env, silent)),
        tags = common.canTag(a, 'evidence', env),
    }
    row.author = nil
    return row
end)

-- Older custody steps, by cursor (the lowest step id the viewer has). The chain itself is never capped.
mdt.callback('records.evidence.custody', { read = true, perm = 'evidence.view' }, function(a, data)
    local id = validate.id(data.id)
    local before = validate.int(data.before, 1)
    if not id or not before then return nil, 'bad_request' end
    if not mdt.can(a, 'evidence.view', target(id)) then return nil, 'restricted' end
    local rows, more = custodyPage(id, before)
    local env = mdt.records.envelope('evidence', id)
    if not env or not mdt.can(a, 'evidence.view', env, { silent = true }) then return nil, 'restricted' end
    return { rows = rows, more = more }
end)

mdt.callback('records.evidence.create', { perm = 'evidence.create' }, function(a, data)
    local title = validate.text(data.title, 160)
    if not title then return nil, 'bad_title' end
    local kind = data.kind == nil and 'other' or validate.enum(data.kind, KINDS)
    local serial = validate.text(data.serial or '', 64, true)
    local location = validate.text(data.location or '', 160, true)
    local collected = (data.collected == nil or data.collected == 0) and os.time() or common.time(data.collected)
    local visibility = data.visibility == nil and 'internal' or validate.enum(data.visibility, CREATE_VISIBILITY)
    if not kind or not serial or not location or not collected or not visibility then return nil, 'bad_request' end

    -- First holder: a locker when one is given, else the officer logging it.
    local first, err
    if data.locker ~= nil then first, err = holder({ type = 'locker', id = data.locker })
    else first = { type = 'officer', id = a.citizenid, name = a.name or a.citizenid } end
    if not first then return nil, err end

    -- Optional link made at once (logging evidence from a report or case page).
    local link
    if data.link ~= nil then
        local def = type(data.link) == 'table' and LINKS[data.link.type]
        local linkId = def and validate.id(data.link.id)
        if not linkId then return nil, 'bad_request' end
        if not mdt.can(a, def.perm .. '.view', { type = data.link.type, id = linkId }) then return nil, 'restricted' end
        link = { type = data.link.type, id = linkId }
    end

    local granting = mdt.granting(a, 'evidence.create')
    local wanted = validate.int(data.department, 1)
    local department = (wanted and common.has(granting, wanted) and wanted) or (common.has(granting, a.primary) and a.primary) or granting[1]

    local id = common.newId()
    if not id then return nil, 'id_unavailable' end

    local statements = {
        { query = [[INSERT INTO blue_mdt_evidence (id, title, kind, serial, location, status, holder_type, holder_id, holder_name, author, author_name, collected_at)
            VALUES (?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), 'held', ?, ?, ?, ?, ?, FROM_UNIXTIME(?))]],
            values = { id, title, kind, serial, location, first.type, first.id, first.name, a.citizenid, a.name or '', collected } },
        custody(id, 'collected', {}, first, a, location ~= '' and ('Collected at %s'):format(location) or 'Collected'),
    }
    if link then
        statements[#statements + 1] = { query = 'INSERT INTO blue_mdt_evidence_links (evidence_id, record_type, record_id, added_by) VALUES (?, ?, ?, ?)', values = { id, link.type, link.id, a.citizenid } }
    end

    -- Under both records' locks through the commit (the new id's lock serializes too): the linked record
    -- is still visible and, for a report, still open to content changes.
    local locks = { { 'evidence', id } }
    if link then locks[2] = { link.type, link.id } end
    local ok, failure = mdt.records.lockMany(locks, mdt.records.create, a, 'evidence', id, statements, { department = department, visibility = visibility, check = link and function(live)
        if not mdt.can(live, LINKS[link.type].perm .. '.view', link, { silent = true }) then return false, 'restricted' end
        if link.type == 'report' then return common.reportContent(link.id) end
        return true
    end or nil })
    if not ok then return nil, failure end

    mdt.revisions.save(a, 'evidence', id, { title = title, kind = kind, serial = serial, location = location, collected = collected }, { summary = 'Logged', force = true })
    common.changed('evidence', id, 'evidence.view')
    if link then common.changed(link.type, link.id, LINKS[link.type].perm .. '.view') end
    return { id = id }
end)

mdt.callback('records.evidence.update', { perm = 'evidence.edit' }, function(a, data)
    return write(a, data, 'evidence.edit', function(row)
        local before = fields(row)
        local title = data.title == nil and row.title or validate.text(data.title, 160)
        local kind = data.kind == nil and row.kind or validate.enum(data.kind, KINDS)
        local serial = data.serial == nil and before.serial or validate.text(data.serial, 64, true)
        local location = data.location == nil and before.location or validate.text(data.location, 160, true)
        local collected = data.collected == nil and before.collected or (data.collected == 0 and 0 or common.time(data.collected))
        if not title then return nil, 'bad_title' end
        if not kind or not serial or not location or not collected then return nil, 'bad_request' end

        local after = { title = title, kind = kind, serial = serial, location = location, collected = collected }
        if not mdt.audit.diff(before, after) then return true end

        local saved, err = mdt.records.update(a, 'evidence', row.id, {
            { query = "UPDATE blue_mdt_evidence SET title = ?, kind = ?, serial = NULLIF(?, ''), location = NULLIF(?, ''), collected_at = FROM_UNIXTIME(NULLIF(?, 0)) WHERE id = ?",
                values = { title, kind, serial, location, collected, row.id } },
        })
        if not saved then return nil, err end

        common.history(a, 'evidence', row.id, 'evidence.edit', before, after, 'Details changed', after)
        common.changed('evidence', row.id, 'evidence.view')
        return true
    end)
end)

mdt.callback('records.evidence.addPhoto', { perm = 'evidence.edit' }, function(a, data)
    local url = validate.imageUrl(data.url)
    local label = validate.text(data.label or '', 120, true)
    if not url then return nil, 'bad_url' end
    if not label then return nil, 'bad_request' end

    return write(a, data, 'evidence.edit', function(row)
        if (tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_evidence_photos WHERE evidence_id = ?', { row.id })) or 0) >= MAX_PHOTOS then return nil, 'too_many' end
        local saved, err = mdt.records.update(a, 'evidence', row.id, {
            { query = "INSERT INTO blue_mdt_evidence_photos (evidence_id, url, label, added_by) VALUES (?, ?, NULLIF(?, ''), ?)", values = { row.id, url, label, a.citizenid } },
        })
        if not saved then return nil, err end
        common.history(a, 'evidence', row.id, 'evidence.edit', { photo = false }, { photo = url }, 'Photo added')
        common.changed('evidence', row.id, 'evidence.view')
        return photosOf(row.id)
    end)
end)

mdt.callback('records.evidence.removePhoto', { perm = 'evidence.edit' }, function(a, data)
    local photo = validate.int(data.photo, 1)
    if not photo then return nil, 'bad_request' end

    return write(a, data, 'evidence.edit', function(row)
        local url = MySQL.scalar.await('SELECT url FROM blue_mdt_evidence_photos WHERE id = ? AND evidence_id = ?', { photo, row.id })
        if not url then return nil, 'not_found' end
        local saved, err = mdt.records.update(a, 'evidence', row.id, {
            { query = 'DELETE FROM blue_mdt_evidence_photos WHERE id = ? AND evidence_id = ?', values = { photo, row.id } },
        })
        if not saved then return nil, err end
        common.history(a, 'evidence', row.id, 'evidence.edit', { photo = url }, { photo = false }, 'Photo removed')
        common.changed('evidence', row.id, 'evidence.view')
        return photosOf(row.id)
    end)
end)

-- Transfer to an officer or locker, release to a person, or destroy. The current holder comes from the
-- database, never the client. Released and destroyed evidence takes no further custody steps.
mdt.callback('records.evidence.transfer', { perm = 'evidence.transfer' }, function(a, data)
    local status = ACTIONS[data.action]
    local reason = validate.text(data.reason, 255)
    local expectedStep = validate.int(data.expectedStep, 1, 9007199254740991)
    if not status or not expectedStep then return nil, 'bad_request' end
    if not reason or utf8.len(reason) < 3 then return nil, 'reason_required' end

    return write(a, data, 'evidence.transfer', function(row)
        -- write() acquired the evidence lock before load(). Even a round trip
        -- back to the same holder requires review of the new custody step.
        if tonumber(row.custodyStep) ~= expectedStep then return nil, 'stale' end
        if row.status ~= 'held' then return nil, 'evidence_closed' end

        local to, err
        if data.action == 'transfer' then
            to, err = holder(data.to)
            if not to then return nil, err end
            if to.type == row.holderType and to.id == row.holderId then return nil, 'same_holder' end
        elseif data.action == 'release' then
            local cid = type(data.to) == 'table' and validate.citizenid(data.to.id)
            if not cid then return nil, 'bad_request' end
            local person = MySQL.single.await('SELECT citizenid, charinfo FROM players WHERE citizenid = ?', { cid })
            if not person then return nil, 'unknown_person' end
            local info = validate.json(person.charinfo, {})
            local name = ('%s %s'):format(info.firstname or '', info.lastname or ''):match('^%s*(.-)%s*$')
            to = { type = 'person', id = cid, name = name ~= '' and name or cid }
        else
            to = {}
        end

        local from = { type = row.holderType, id = row.holderId, name = row.holderName }
        local statements = {
            custody(row.id, data.action == 'transfer' and 'transfer' or (data.action == 'release' and 'released' or 'destroyed'), from, to, a, reason),
            { query = "UPDATE blue_mdt_evidence SET status = ?, holder_type = NULLIF(?, ''), holder_id = NULLIF(?, ''), holder_name = NULLIF(?, '') WHERE id = ?",
                values = { status, to.type or '', to.id or '', to.name or '', row.id } },
        }
        -- The `transfer` action: a custodian needs evidence.transfer, not evidence.edit.
        local saved, failure = mdt.records.update(a, 'evidence', row.id, statements, { action = 'transfer' })
        if not saved then return nil, failure end

        common.history(a, 'evidence', row.id, 'evidence.transfer',
            { status = row.status, holder = ('%s:%s'):format(row.holderType or '', row.holderId or '') },
            { status = status, holder = ('%s:%s'):format(to.type or '', to.id or '') },
            ('%s: %s'):format(data.action == 'transfer' and ('Transferred to ' .. to.name) or (data.action == 'release' and ('Released to ' .. to.name) or 'Destroyed'), reason))
        common.changed('evidence', row.id, 'evidence.view')
        return status
    end)
end)

-- Links evidence to a report or case, or unlinks it. Both must be visible; the actor edits at least one
-- side, and the change is recorded (revision and audit) on the side they edit. A report's links are its
-- content: refused unless the report is a draft or returned, whichever side is edited.
mdt.callback('records.evidence.link', { perm = 'evidence.view' }, function(a, data)
    local id, recordType = validate.id(data.id), data.type
    local def = LINKS[recordType]
    local recordId = def and validate.id(data.recordId)
    local linked = data.linked ~= false
    if not id or not recordId then return nil, 'bad_request' end

    -- Both sides stay locked through the commit, so a report cannot be submitted or approved, nor either
    -- side resealed, before the link lands, and every writer of this evidence's links counts in turn.
    return mdt.records.lockMany({ { 'evidence', id }, { recordType, recordId } }, function()
        local row = load(id)
        -- Only fixed fragments (table constants, mdt.sqlFilter) are formatted in; every value is a ? parameter.
        -- qbx-lint: disable-next-line security/sql-concatenation
        local other = MySQL.single.await(('SELECT id, number FROM %s WHERE id = ?'):format(def.table), { recordId })
        if not row or not other then return nil, 'not_found' end
        local evidenceRef, otherRef = target(id), { type = recordType, id = recordId }
        if not mdt.can(a, 'evidence.view', evidenceRef) or not mdt.can(a, def.perm .. '.view', otherRef) then return nil, 'restricted' end

        local side
        if mdt.can(a, 'evidence.edit', evidenceRef) then side = { type = 'evidence', id = id, perm = 'evidence' }
        elseif mdt.can(a, def.perm .. '.edit', otherRef) then side = { type = recordType, id = recordId, perm = def.perm }
        else return nil, 'no_permission' end

        local statement = linked
            and { query = 'INSERT IGNORE INTO blue_mdt_evidence_links (evidence_id, record_type, record_id, added_by) VALUES (?, ?, ?, ?)', values = { id, recordType, recordId, a.citizenid } }
            or { query = 'DELETE FROM blue_mdt_evidence_links WHERE evidence_id = ? AND record_type = ? AND record_id = ?', values = { id, recordType, recordId } }
        -- After the last await: both envelopes still visible to the live actor, the report still open, then
        -- presence and the cap. The core rechecks the side's .edit.
        local unchanged = false
        local saved, err = mdt.records.update(a, side.type, side.id, { statement }, { check = function(live)
            local silent = { silent = true }
            if not mdt.can(live, 'evidence.view', evidenceRef, silent) or not mdt.can(live, def.perm .. '.view', otherRef, silent) then return false, 'restricted' end
            if recordType == 'report' then
                local open, why = common.reportContent(recordId)
                if not open then return false, why end
            end
            local present = MySQL.scalar.await('SELECT 1 FROM blue_mdt_evidence_links WHERE evidence_id = ? AND record_type = ? AND record_id = ?', { id, recordType, recordId }) ~= nil
            if present == linked then unchanged = true; return false, 'unchanged' end
            if linked and (tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_evidence_links WHERE evidence_id = ?', { id })) or 0) >= MAX_LINKS then return false, 'too_many' end
            return true
        end })
        if unchanged then return true end
        if not saved then return nil, err end

        local key = side.type == 'evidence' and (recordType .. ':' .. recordId) or ('evidence:' .. id)
        local before, after = { links = {} }, { links = {} }
        table.insert(linked and after.links or before.links, key)
        local summary = side.type == 'evidence' and ('%s %s #%d'):format(linked and 'Linked to' or 'Unlinked from', def.label, other.number)
            or ('%s evidence #%d'):format(linked and 'Linked' or 'Unlinked', row.number)
        common.history(a, side.type, side.id, side.perm .. '.edit', before, after, summary)
        common.changed('evidence', id, 'evidence.view')
        common.changed(recordType, recordId, def.perm .. '.view')
        return true
    end)
end)

-- Refused while a linked report is submitted or approved: its evidence list is frozen content. The evidence
-- and every linked report stay locked through the delete. Links change only under the evidence lock, so a
-- link added before the locks were taken shows up under them and means one more pass.
mdt.callback('records.evidence.delete', { perm = 'evidence.delete' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    for _ = 1, 3 do
        local reports, others, again = linkedReports(id), {}, false
        for i, reportId in ipairs(reports) do others[i] = { 'report', reportId } end
        local result = table.pack(write(a, data, 'evidence.delete', function(row)
            for _, reportId in ipairs(linkedReports(row.id)) do
                if not common.has(reports, reportId) then again = true; return end
                local open, why = common.reportContent(reportId)
                if not open and why == 'report_locked' then return nil, 'linked_frozen_report' end
            end
            -- The custody log stays: it is append-only, even for an entry logged by mistake.
            local pushDeleted = common.deleting('evidence', row.id, 'evidence.view')
            local ok, err = mdt.records.delete(a, 'evidence', row.id, {
                { query = 'DELETE FROM blue_mdt_evidence WHERE id = ?', values = { row.id } },
                { query = 'DELETE FROM blue_mdt_evidence_photos WHERE evidence_id = ?', values = { row.id } },
                { query = 'DELETE FROM blue_mdt_evidence_links WHERE evidence_id = ?', values = { row.id } },
            })
            if not ok then return nil, err end
            mdt.audit.log(a, { action = 'evidence.delete', record = target(row.id), details = { number = row.number, title = row.title, serial = row.serial, status = row.status } })
            pushDeleted()
            return true
        end, others))
        if not again then return table.unpack(result, 1, result.n) end
    end
    return nil, 'stale'
end)

-- Lockers. Everyone who sees evidence sees the active lockers (transfer targets); evidence.lockers manages
-- the lockers of the departments where it is held. Shared lockers (no department) are for super-admins.
mdt.callback('records.lockers.list', { read = true, perm = 'evidence.view' }, function(a, data)
    local all = validate.bool(data.all)
    local rows = MySQL.query.await('SELECT id, name, department_id, location, active FROM blue_mdt_evidence_lockers ORDER BY name LIMIT 200') or {}
    local managed = mdt.granting(a, 'evidence.lockers')
    local out = {}
    for _, row in ipairs(rows) do
        local active = row.active == 1 or row.active == true
        local manage = a.superadmin or (row.department_id ~= nil and common.has(managed, row.department_id))
        if active or (all and manage) then
            out[#out + 1] = { id = row.id, name = row.name, location = row.location, active = active, department = common.department(row.department_id), manage = manage }
        end
    end
    return { rows = out, manage = a.superadmin or #managed > 0, departments = managed }
end)

mdt.callback('records.lockers.save', { perm = 'evidence.lockers' }, function(a, data)
    local name = validate.text(data.name, 64)
    local location = validate.text(data.location or '', 160, true)
    local active = data.active == nil or validate.bool(data.active)
    local department = data.department ~= nil and validate.int(data.department, 1) or nil
    if not name then return nil, 'bad_title' end
    if not location then return nil, 'bad_request' end

    local managed = mdt.granting(a, 'evidence.lockers')
    local function mayManage(dept) return a.superadmin or (dept ~= nil and common.has(managed, dept)) end
    if not mayManage(department) then return nil, 'no_permission' end

    local id = data.id ~= nil and validate.int(data.id, 1) or nil
    if data.id ~= nil and not id then return nil, 'bad_request' end
    if id then
        -- Lockers are not records; their saves share the record lock helper under a key no record type uses.
        return mdt.records.lock('evidence_locker', id, function()
            local row = locker(id)
            if not row then return nil, 'not_found' end
            -- The lock and the read awaited: recheck the live actor and its grants. Nothing yields from here to the write.
            if not mdt.can(a, 'evidence.lockers', nil, { silent = true }) then return nil, 'no_permission' end
            managed = mdt.granting(a, 'evidence.lockers')
            if not mayManage(department) or not mayManage(row.department_id) then return nil, 'no_permission' end
            local before = { name = row.name, location = row.location or '', department = row.department_id or 0, active = row.active == 1 or row.active == true }
            local after = { name = name, location = location, department = department or 0, active = active }
            local changes = mdt.audit.diff(before, after)
            if not changes then return { id = id } end
            MySQL.update.await("UPDATE blue_mdt_evidence_lockers SET name = ?, location = NULLIF(?, ''), department_id = NULLIF(?, 0), active = ? WHERE id = ?",
                { name, location, department or 0, active and 1 or 0, id })
            mdt.audit.log(a, { action = 'evidence.lockers', details = { locker = id, changes = changes } })
            return { id = id }
        end)
    end

    local newId = MySQL.insert.await("INSERT INTO blue_mdt_evidence_lockers (name, location, department_id, active) VALUES (?, NULLIF(?, ''), NULLIF(?, 0), ?)",
        { name, location, department or 0, active and 1 or 0 })
    mdt.audit.log(a, { action = 'evidence.lockers', details = { locker = newId, created = { name = name, location = location, department = department } } })
    return { id = newId }
end)
