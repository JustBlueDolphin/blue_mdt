-- Bulletins and SOPs. A bulletin is a board post (pinned, categorised, optionally expiring). An SOP is a
-- standing procedure with released versions; members acknowledge the current version and supervisors see
-- who has and has not. Both bodies are live documents in the shared editor.
local mdt = require 'server.mdt'

local validate = mdt.validate
local SILENT <const> = { silent = true }
local YEAR <const> = 366 * 86400

-- Categories are fixed here so lists can filter on them. Add or rename freely; keep the keys short.
local BULLETIN_CATEGORIES <const> = {
    { value = 'general', label = 'General' },
    { value = 'announcement', label = 'Announcement' },
    { value = 'operations', label = 'Operations' },
    { value = 'training', label = 'Training' },
    { value = 'event', label = 'Event' },
    { value = 'recruitment', label = 'Recruitment' },
}
local SOP_CATEGORIES <const> = {
    { value = 'general', label = 'General' },
    { value = 'patrol', label = 'Patrol' },
    { value = 'traffic', label = 'Traffic' },
    { value = 'force', label = 'Use of force' },
    { value = 'custody', label = 'Custody' },
    { value = 'investigations', label = 'Investigations' },
    { value = 'court', label = 'Court' },
    { value = 'medical', label = 'Medical' },
    { value = 'administration', label = 'Administration' },
}

local function lookup(list)
    local out = {}
    for _, entry in ipairs(list) do out[entry.value] = entry.label end
    return out
end

local BCAT, SCAT = lookup(BULLETIN_CATEGORIES), lookup(SOP_CATEGORIES)

local CATEGORY <const> = 'Bulletins and SOPs'
local everyone = { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 }

mdt.permission('bulletins.view', 'Read bulletins', 'See the bulletin board of your department and the bulletins shared with it.', { category = CATEGORY, default = everyone })
mdt.permission('bulletins.create', 'Post bulletins', 'Post new bulletins for your department.', { category = CATEGORY, default = { police = 2, doj = 1, ems = 2 } })
mdt.permission('bulletins.edit', 'Edit bulletins', "Change the title, category, expiry and text of your department's bulletins.", { category = CATEGORY, default = { police = 2, doj = 1, ems = 2 } })
mdt.permission('bulletins.pin', 'Pin bulletins', 'Pin bulletins to the top of the board, or unpin them.', { category = CATEGORY, default = { police = 3, doj = 2, ems = 3 } })
mdt.permission('bulletins.delete', 'Delete bulletins', "Delete your department's bulletins.", { category = CATEGORY, default = { police = 3, doj = 2, ems = 3 } })
mdt.permission('bulletins.access', 'Restrict bulletins', 'Change who may see a bulletin, and its tags.', { category = CATEGORY })
mdt.permission('bulletins.seal', 'Sealed bulletins', 'See and change sealed bulletins.', { category = CATEGORY })
mdt.permission('bulletins.publish', 'Publish bulletins', 'Make a bulletin public.', { category = CATEGORY })
mdt.permission('bulletins.notices', 'Manage notices', 'Publish department notices, view earlier versions and track read receipts.', { category = CATEGORY, default = { police = 3, doj = 2, ems = 3 } })
mdt.permission('bulletins.block', 'Require notice acknowledgement', 'With Manage notices, publish or withdraw notices that block the MDT until acknowledged.', { category = CATEGORY, default = { police = 4, doj = 3, ems = 4 } })

mdt.permission('sops.view', 'Read SOPs', 'Read the standard operating procedures and acknowledge them.', { category = CATEGORY, default = everyone })
mdt.permission('sops.create', 'Write SOPs', 'Start new SOPs for your department.', { category = CATEGORY, default = { police = 3, doj = 2, ems = 3 } })
mdt.permission('sops.edit', 'Edit SOPs', "Change the draft text and details of your department's SOPs.", { category = CATEGORY, default = { police = 3, doj = 2, ems = 3 } })
mdt.permission('sops.release', 'Release SOP versions', 'Release the current draft as a new version. Everyone must acknowledge it again.', { category = CATEGORY, default = { police = 4, doj = 3, ems = 4 } })
mdt.permission('sops.acks', 'Track acknowledgements', 'See who has and has not acknowledged the current version.', { category = CATEGORY, default = { police = 2, doj = 1, ems = 2 } })
mdt.permission('sops.delete', 'Delete SOPs', "Delete your department's SOPs and their history.", { category = CATEGORY, default = { police = 4, doj = 3, ems = 4 } })
mdt.permission('sops.access', 'Restrict SOPs', 'Change who may see an SOP, and its tags.', { category = CATEGORY })
mdt.permission('sops.seal', 'Sealed SOPs', 'See and change sealed SOPs.', { category = CATEGORY })
mdt.permission('sops.publish', 'Publish SOPs', 'Make an SOP public.', { category = CATEGORY })

require 'modules.bulletins.notices'

mdt.record('bulletin', {
    label = 'Bulletin',
    permission = 'bulletins',
    prefix = '#',
    icon = 'bell',
    colour = '#ffd8a8',
    route = { page = 'bulletin', param = 'id' },
    info = function(ids)
        local out = {}
        for _, row in ipairs(MySQL.query.await('SELECT id, title, category FROM blue_mdt_bulletins WHERE id IN (?)', { ids }) or {}) do
            out[row.id] = { title = row.title, subtitle = ('Bulletin · %s'):format(BCAT[row.category] or row.category) }
        end
        return out
    end,
    search = function(_, query, limit)
        local out = {}
        local rows = MySQL.query.await('SELECT id, title FROM blue_mdt_bulletins WHERE title LIKE ? ORDER BY created_at DESC LIMIT ?', { validate.like(query), limit }) or {}
        for i, row in ipairs(rows) do out[i] = { id = row.id, title = row.title, subtitle = 'Bulletin' } end
        return out
    end,
})

local function sopTitle(row)
    return row.code and row.code ~= '' and ('%s %s'):format(row.code, row.title) or row.title
end

mdt.record('sop', {
    label = 'SOP',
    permission = 'sops',
    prefix = '#',
    icon = 'book',
    colour = '#96f2d7',
    route = { page = 'sop', param = 'id' },
    info = function(ids)
        local out = {}
        for _, row in ipairs(MySQL.query.await('SELECT id, title, code, version FROM blue_mdt_bulletins_sops WHERE id IN (?)', { ids }) or {}) do
            out[row.id] = { title = sopTitle(row), subtitle = row.version > 0 and ('SOP · version %d'):format(row.version) or 'SOP · draft' }
        end
        return out
    end,
    search = function(_, query, limit)
        local like = validate.like(query)
        local out = {}
        local rows = MySQL.query.await('SELECT id, title, code FROM blue_mdt_bulletins_sops WHERE title LIKE ? OR code LIKE ? ORDER BY title LIMIT ?', { like, like, limit }) or {}
        for i, row in ipairs(rows) do out[i] = { id = row.id, title = sopTitle(row), subtitle = 'SOP' } end
        return out
    end,
})

mdt.doc('bulletin.body', { label = 'Bulletin', record = 'bulletin', view = 'bulletins.view', edit = 'bulletins.edit' })
-- The SOP's live document is its working draft, for editors only. Readers see the released versions, which
-- are frozen copies of the draft's render (blue_mdt_bulletins_sop_versions).
mdt.doc('sop.body', { label = 'SOP draft', record = 'sop', view = 'sops.edit', edit = 'sops.edit' })

local function contains(list, value)
    for i = 1, #list do
        if list[i] == value then return true end
    end
    return false
end

---A fresh server-side id.
---@return string?
local function newId()
    return validate.id(MySQL.scalar.await('SELECT UUID()'))
end

---The department a new record goes to: the one asked for when the actor may create there, else the primary.
---@param a MdtActor
---@param perm string
---@param wanted any
---@return integer?
local function homeFor(a, perm, wanted)
    local allowed = a.superadmin and a.departments or mdt.granting(a, perm)
    local id = validate.int(wanted, 1)
    if id and (contains(allowed, id) or a.superadmin and mdt.directory.get(id)) then return id end
    if a.primary and contains(allowed, a.primary) then return a.primary end
    return allowed[1]
end

---Plain text of a document, without reference tokens (those resolve per viewer in the full view).
local function excerpts(docType, ids)
    local out = {}
    if #ids == 0 then return out end
    for _, row in ipairs(MySQL.query.await('SELECT record_id, LEFT(text, 600) AS text FROM blue_mdt_documents WHERE doc_type = ? AND record_id IN (?)', { docType, ids }) or {}) do
        local text = (row.text or ''):gsub('[@#][%w%-_:%.]+', ''):gsub('%s+', ' '):match('^%s*(.-)%s*$')
        if utf8.len(text) and utf8.len(text) > 280 then text = text:sub(1, utf8.offset(text, 281) - 1) .. '…' end
        out[row.record_id] = text
    end
    return out
end


-- ── Bulletins ────────────────────────────────────────────────────────────────────────────────────────

local function readBulletin(id)
    return MySQL.single.await([[SELECT id, title, category, pinned, UNIX_TIMESTAMP(pinned_at) AS pinnedAt, UNIX_TIMESTAMP(expires_at) AS expiresAt,
        author_name AS authorName, UNIX_TIMESTAMP(created_at) AS at, UNIX_TIMESTAMP(updated_at) AS updatedAt FROM blue_mdt_bulletins WHERE id = ?]], { id })
end

---Expiry from the payload: nil (no change), false (never) or unix seconds within a year.
local function expiry(value)
    if value == nil then return nil end
    if value == false or value == 0 or value == '' then return false end
    local at = validate.int(value, 1)
    local now = os.time()
    if not at or at <= now or at > now + YEAR then return nil, 'bad_expiry' end
    return at
end

-- Board and SOP metadata are separate: a reader of SOPs alone (or one denied bulletins.view) still opens SOPs.
mdt.callback('bulletins.meta', { read = true, perm = 'bulletins.view' }, function(a)
    return {
        bulletinCategories = BULLETIN_CATEGORIES,
        create = { bulletins = a.superadmin and a.departments or mdt.granting(a, 'bulletins.create') },
        pin = a.superadmin and a.departments or mdt.granting(a, 'bulletins.pin'),
    }
end)

mdt.callback('bulletins.sops.meta', { read = true, perm = 'sops.view' }, function(a)
    return {
        sopCategories = SOP_CATEGORIES,
        create = { sops = a.superadmin and a.departments or mdt.granting(a, 'sops.create') },
    }
end)

mdt.callback('bulletins.list', { read = true, perm = 'bulletins.view' }, function(a, data)
    local page = validate.page(data, 20)
    local category = data.category ~= nil and data.category ~= '' and validate.enum(data.category, BCAT) or ''
    local query = validate.text(data.query, 64, true) or ''
    local expired = validate.bool(data.expired)
    if not category then return nil, 'bad_request' end

    local policy, policyParams = mdt.sqlFilter(a, 'bulletins.view', 'bulletin', 'r')
    local base = [[FROM blue_mdt_bulletins b JOIN blue_mdt_records r ON r.record_type = 'bulletin' AND r.record_id = b.id
        WHERE (? = '' OR b.category = ?) AND (? = '' OR b.title LIKE ?) AND (? = 1 OR b.expires_at IS NULL OR b.expires_at > NOW()) AND ]] .. policy
    local params = { category, category, query, validate.like(query), expired and 1 or 0 }
    for _, v in ipairs(policyParams) do params[#params + 1] = v end

    local total = MySQL.scalar.await('SELECT COUNT(*) ' .. base, params) or 0
    local paged = { table.unpack(params) }
    paged[#paged + 1], paged[#paged + 2] = page.perPage, page.offset

    local rows = MySQL.query.await([[SELECT b.id, b.title, b.category, b.pinned, UNIX_TIMESTAMP(b.pinned_at) AS pinnedAt, UNIX_TIMESTAMP(b.expires_at) AS expiresAt,
        b.author_name AS authorName, UNIX_TIMESTAMP(b.created_at) AS at, r.department_id AS department, r.visibility ]] .. base
        .. ' ORDER BY b.pinned DESC, b.pinned_at DESC, b.created_at DESC LIMIT ? OFFSET ?', paged) or {}
    rows = mdt.filter(a, 'bulletins.view', 'bulletin', rows)

    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    local texts = excerpts('bulletin.body', ids)
    local now = os.time()
    for _, row in ipairs(rows) do
        row.pinned = row.pinned == 1 or row.pinned == true
        row.expired = row.expiresAt ~= nil and row.expiresAt <= now
        row.excerpt = texts[row.id] or ''
    end

    return validate.pageResult(rows, total, page)
end)

mdt.callback('bulletins.get', { read = true, perm = 'bulletins.view' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local target = { type = 'bulletin', id = id }
    local ok, err = mdt.can(a, 'bulletins.view', target)
    if not ok then return nil, err end

    local row = readBulletin(id)
    if not row then return nil, 'not_found' end
    local env = mdt.records.envelope('bulletin', id)
    if not env or not mdt.can(a, 'bulletins.view', target, SILENT) then return nil, 'restricted' end

    row.pinned = row.pinned == 1 or row.pinned == true
    row.expired = row.expiresAt ~= nil and row.expiresAt <= os.time()
    row.department = env.department
    row.visibility = env.visibility
    row.tags = env.tags
    row.can = {
        edit = mdt.can(a, 'bulletins.edit', target, SILENT),
        pin = mdt.can(a, 'bulletins.pin', target, SILENT) and mdt.can(a, 'bulletins.edit', target, SILENT),
        delete = mdt.can(a, 'bulletins.delete', target, SILENT),
        access = mdt.can(a, 'bulletins.access', target, SILENT),
    }
    return row
end)

mdt.callback('bulletins.create', { perm = 'bulletins.create' }, function(a, data)
    local title = validate.text(data.title, 120)
    local category = data.category == nil and 'general' or validate.enum(data.category, BCAT)
    local expires, err = expiry(data.expiresAt)
    if err then return nil, err end
    if not title or not category then return nil, 'bad_request' end

    local department = homeFor(a, 'bulletins.create', data.department)
    if not department then return nil, 'no_permission' end

    local pinned = validate.bool(data.pinned)
    if pinned and not (a.superadmin or contains(mdt.granting(a, 'bulletins.pin'), department)) then return nil, 'no_permission' end

    local id = newId()
    if not id then return nil, 'server_error' end

    local ok, failure = mdt.records.create(a, 'bulletin', id, {
        { query = [[INSERT INTO blue_mdt_bulletins (id, title, category, pinned, pinned_at, expires_at, author_name)
            VALUES (?, ?, ?, ?, IF(? = 1, NOW(), NULL), IF(? = 0, NULL, FROM_UNIXTIME(?)), ?)]],
            values = { id, title, category, pinned and 1 or 0, pinned and 1 or 0, expires or 0, expires or 0, a.name } },
    }, { department = department, visibility = 'internal', category = category })
    if not ok then return nil, failure end

    local snapshot = { title = title, category = category, pinned = pinned, expiresAt = expires or nil }
    mdt.revisions.save(a, 'bulletin', id, snapshot, { summary = 'Posted' })
    mdt.audit.log(a, { action = 'bulletins.create', record = { type = 'bulletin', id = id }, details = snapshot })
    mdt.broadcastRecord('bulletin', id, 'bulletins.changed', { id = id })

    return { id = id }
end)

mdt.callback('bulletins.update', { perm = 'bulletins.edit' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    if not mdt.can(a, 'bulletins.edit', { type = 'bulletin', id = id }) then return nil, 'no_permission' end

    local row = readBulletin(id)
    if not row then return nil, 'not_found' end

    local title = data.title == nil and row.title or validate.text(data.title, 120)
    local category = data.category == nil and row.category or validate.enum(data.category, BCAT)
    local expires, err = expiry(data.expiresAt)
    if err then return nil, err end
    if not title or not category then return nil, 'bad_request' end
    if expires == nil then expires = row.expiresAt or false end

    local before = { title = row.title, category = row.category, expiresAt = row.expiresAt }
    local after = { title = title, category = category, expiresAt = expires or nil }
    local changes = mdt.audit.diff(before, after)
    if not changes then return true end

    local ok, failure = mdt.records.update(a, 'bulletin', id, {
        { query = 'UPDATE blue_mdt_bulletins SET title = ?, category = ?, expires_at = IF(? = 0, NULL, FROM_UNIXTIME(?)) WHERE id = ?',
            values = { title, category, expires or 0, expires or 0, id } },
    }, { category = category })
    if not ok then return nil, failure end

    mdt.revisions.save(a, 'bulletin', id, after, { summary = 'Details changed' })
    mdt.audit.log(a, { action = 'bulletins.edit', record = { type = 'bulletin', id = id }, details = changes })
    mdt.broadcastRecord('bulletin', id, 'bulletins.changed', { id = id })

    return true
end)

mdt.callback('bulletins.pin', { perm = 'bulletins.pin' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local pinned = validate.bool(data.pinned)
    if not mdt.can(a, 'bulletins.pin', { type = 'bulletin', id = id }) then return nil, 'no_permission' end

    local row = readBulletin(id)
    if not row then return nil, 'not_found' end
    if (row.pinned == 1 or row.pinned == true) == pinned then return true end

    -- Checked update: pinning changes the bulletin, so it also needs bulletins.edit on it.
    local ok, failure = mdt.records.update(a, 'bulletin', id, {
        { query = 'UPDATE blue_mdt_bulletins SET pinned = ?, pinned_at = IF(? = 1, NOW(), NULL) WHERE id = ?', values = { pinned and 1 or 0, pinned and 1 or 0, id } },
    })
    if not ok then return nil, failure end
    if not mdt.can(a, 'bulletins.pin', { type = 'bulletin', id = id }, SILENT) then return nil, 'no_permission' end

    mdt.revisions.save(a, 'bulletin', id, nil, { summary = pinned and 'Pinned' or 'Unpinned', changes = { pinned = { not pinned, pinned } } })
    mdt.audit.log(a, { action = 'bulletins.pin', record = { type = 'bulletin', id = id }, details = { pinned = pinned } })
    mdt.broadcastRecord('bulletin', id, 'bulletins.changed', { id = id })

    return true
end)

mdt.callback('bulletins.delete', { perm = 'bulletins.delete' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end

    local row = readBulletin(id)
    if not row then return nil, 'not_found' end

    local readers = mdt.readers('bulletin', id)
    local ok, failure = mdt.records.delete(a, 'bulletin', id, {
        { query = 'DELETE FROM blue_mdt_bulletins WHERE id = ?', values = { id } },
    })
    if not ok then return nil, failure end

    mdt.audit.log(a, { action = 'bulletins.delete', record = { type = 'bulletin', id = id }, details = { title = row.title } })
    mdt.pushActors(readers, 'bulletins.changed', { id = id, deleted = true })

    return true
end)

-- ── SOPs ─────────────────────────────────────────────────────────────────────────────────────────────

local function readSop(id)
    return MySQL.single.await([[SELECT id, title, code, category, version, require_ack AS requireAck, UNIX_TIMESTAMP(released_at) AS releasedAt,
        released_name AS releasedName, author_name AS authorName, UNIX_TIMESTAMP(created_at) AS at, UNIX_TIMESTAMP(updated_at) AS updatedAt
        FROM blue_mdt_bulletins_sops WHERE id = ?]], { id })
end

local function sopCode(value)
    if value == nil or value == '' then return '' end
    local code = validate.text(value, 24)
    return code and code:match('^[%w%-%. ]+$') and code:upper() or nil
end

mdt.callback('bulletins.sops.list', { read = true, perm = 'sops.view' }, function(a, data)
    local page = validate.page(data, 25)
    local category = data.category ~= nil and data.category ~= '' and validate.enum(data.category, SCAT) or ''
    local query = validate.text(data.query, 64, true) or ''
    local pending = validate.bool(data.pending)
    if not category then return nil, 'bad_request' end

    local policy, policyParams = mdt.sqlFilter(a, 'sops.view', 'sop', 'r')
    local base = [[FROM blue_mdt_bulletins_sops s JOIN blue_mdt_records r ON r.record_type = 'sop' AND r.record_id = s.id
        LEFT JOIN blue_mdt_bulletins_sop_acks k ON k.sop_id = s.id AND k.version = s.version AND k.citizenid = ?
        WHERE (? = '' OR s.category = ?) AND (? = '' OR s.title LIKE ? OR s.code LIKE ?)
        AND (? = 0 OR (s.version > 0 AND s.require_ack = 1 AND k.citizenid IS NULL)) AND ]] .. policy
    local like = validate.like(query)
    local params = { a.citizenid, category, category, query, like, like, pending and 1 or 0 }
    for _, v in ipairs(policyParams) do params[#params + 1] = v end

    local total = MySQL.scalar.await('SELECT COUNT(*) ' .. base, params) or 0
    local paged = { table.unpack(params) }
    paged[#paged + 1], paged[#paged + 2] = page.perPage, page.offset

    local rows = MySQL.query.await([[SELECT s.id, s.title, s.code, s.category, s.version, s.require_ack AS requireAck, UNIX_TIMESTAMP(s.released_at) AS releasedAt,
        UNIX_TIMESTAMP(s.updated_at) AS updatedAt, r.department_id AS department, r.visibility, UNIX_TIMESTAMP(k.acknowledged_at) AS acknowledgedAt ]] .. base
        .. ' ORDER BY s.category, s.code, s.title LIMIT ? OFFSET ?', paged) or {}
    rows = mdt.filter(a, 'sops.view', 'sop', rows)

    for _, row in ipairs(rows) do
        row.requireAck = row.requireAck == 1 or row.requireAck == true
        row.acknowledged = row.acknowledgedAt ~= nil
    end

    return validate.pageResult(rows, total, page)
end)

mdt.callback('bulletins.sops.get', { read = true, perm = 'sops.view' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local target = { type = 'sop', id = id }
    local ok, err = mdt.can(a, 'sops.view', target)
    if not ok then return nil, err end

    local row = readSop(id)
    if not row then return nil, 'not_found' end

    local mine = row.version > 0 and MySQL.scalar.await('SELECT UNIX_TIMESTAMP(acknowledged_at) FROM blue_mdt_bulletins_sop_acks WHERE sop_id = ? AND version = ? AND citizenid = ?', { id, row.version, a.citizenid }) or nil

    local env = mdt.records.envelope('sop', id)
    if not env or not mdt.can(a, 'sops.view', target, SILENT) then return nil, 'restricted' end

    row.requireAck = row.requireAck == 1 or row.requireAck == true
    row.acknowledgedAt = mine
    row.department = env.department
    row.visibility = env.visibility
    row.tags = env.tags
    row.can = {
        edit = mdt.can(a, 'sops.edit', target, SILENT),
        release = mdt.can(a, 'sops.release', target, SILENT) and mdt.can(a, 'sops.edit', target, SILENT),
        acks = mdt.can(a, 'sops.acks', target, SILENT),
        delete = mdt.can(a, 'sops.delete', target, SILENT),
        access = mdt.can(a, 'sops.access', target, SILENT),
    }
    return row
end)

-- Every released version, newest first, paged.
mdt.callback('bulletins.sops.versions', { read = true, perm = 'sops.view' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local page = validate.page(data, 20)
    local target = { type = 'sop', id = id }
    local ok, err = mdt.can(a, 'sops.view', target)
    if not ok then return nil, err end

    local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_bulletins_sop_versions WHERE sop_id = ?', { id }) or 0
    local rows = MySQL.query.await([[SELECT version, note, released_name AS releasedName, UNIX_TIMESTAMP(released_at) AS at
        FROM blue_mdt_bulletins_sop_versions WHERE sop_id = ? ORDER BY version DESC LIMIT ? OFFSET ?]], { id, page.perPage, page.offset }) or {}
    if not mdt.can(a, 'sops.view', target, SILENT) then return nil, 'restricted' end

    return validate.pageResult(rows, total, page)
end)

mdt.callback('bulletins.sops.version', { read = true, perm = 'sops.view' }, function(a, data)
    local id = validate.id(data.id)
    local version = validate.int(data.version, 1)
    if not id or not version then return nil, 'bad_request' end
    local target = { type = 'sop', id = id }
    local ok, err = mdt.can(a, 'sops.view', target)
    if not ok then return nil, err end

    local row = MySQL.single.await([[SELECT version, html, note, released_name AS releasedName, UNIX_TIMESTAMP(released_at) AS at
        FROM blue_mdt_bulletins_sop_versions WHERE sop_id = ? AND version = ?]], { id, version })
    if not row then return nil, 'not_found' end
    if not mdt.can(a, 'sops.view', target, SILENT) then return nil, 'restricted' end

    row.html = row.html or ''
    return row
end)

mdt.callback('bulletins.sops.create', { perm = 'sops.create' }, function(a, data)
    local title = validate.text(data.title, 120)
    local code = sopCode(data.code)
    local category = data.category == nil and 'general' or validate.enum(data.category, SCAT)
    local requireAck = data.requireAck == nil or validate.bool(data.requireAck)
    if not title or not code or not category then return nil, 'bad_request' end

    local department = homeFor(a, 'sops.create', data.department)
    if not department then return nil, 'no_permission' end

    local id = newId()
    if not id then return nil, 'server_error' end

    local ok, failure = mdt.records.create(a, 'sop', id, {
        { query = "INSERT INTO blue_mdt_bulletins_sops (id, title, code, category, require_ack, author_name) VALUES (?, ?, NULLIF(?, ''), ?, ?, ?)",
            values = { id, title, code, category, requireAck and 1 or 0, a.name } },
    }, { department = department, visibility = 'internal', category = category })
    if not ok then return nil, failure end

    local snapshot = { title = title, code = code ~= '' and code or nil, category = category, requireAck = requireAck }
    mdt.revisions.save(a, 'sop', id, snapshot, { summary = 'Draft started' })
    mdt.audit.log(a, { action = 'sops.create', record = { type = 'sop', id = id }, details = snapshot })
    mdt.broadcastRecord('sop', id, 'bulletins.sopsChanged', { id = id })

    return { id = id }
end)

mdt.callback('bulletins.sops.update', { perm = 'sops.edit' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    if not mdt.can(a, 'sops.edit', { type = 'sop', id = id }) then return nil, 'no_permission' end

    local row = readSop(id)
    if not row then return nil, 'not_found' end

    local title = data.title == nil and row.title or validate.text(data.title, 120)
    local code = data.code == nil and (row.code or '') or sopCode(data.code)
    local category = data.category == nil and row.category or validate.enum(data.category, SCAT)
    local requireAck = data.requireAck == nil and (row.requireAck == 1 or row.requireAck == true) or validate.bool(data.requireAck)
    if not title or not code or not category then return nil, 'bad_request' end

    local before = { title = row.title, code = row.code, category = row.category, requireAck = row.requireAck == 1 or row.requireAck == true }
    local after = { title = title, code = code ~= '' and code or nil, category = category, requireAck = requireAck }
    local changes = mdt.audit.diff(before, after)
    if not changes then return true end

    local ok, failure = mdt.records.update(a, 'sop', id, {
        { query = "UPDATE blue_mdt_bulletins_sops SET title = ?, code = NULLIF(?, ''), category = ?, require_ack = ? WHERE id = ?",
            values = { title, code, category, requireAck and 1 or 0, id } },
    }, { category = category })
    if not ok then return nil, failure end

    mdt.revisions.save(a, 'sop', id, after, { summary = 'Details changed' })
    mdt.audit.log(a, { action = 'sops.edit', record = { type = 'sop', id = id }, details = changes })
    mdt.broadcastRecord('sop', id, 'bulletins.sopsChanged', { id = id })

    return true
end)

---Asks the readers of a newly released version to acknowledge it. The notification names no SOP: a stored
---title would outlive a seal, a tag or a revoked role. Each recipient is checked when it is sent, against the
---SOP as it is then, and only members online now (whose access can be decided) are told. Everyone else
---finds it under "To acknowledge".
local ANNOUNCE_LIMIT <const> = 300

local function announce(id, version, department)
    if not department then return end
    CreateThread(function()
        local target = { type = 'sop', id = id }
        local members = mdt.members.of({ department }) or {}
        local sent = 0
        for cid in pairs(members) do
            if sent >= ANNOUNCE_LIMIT then break end
            local src = mdt.sourceOf(cid)
            local reader = src and mdt.actor(src)
            if reader and mdt.can(reader, 'sops.view', target, SILENT) then
                sent = sent + 1
                mdt.notify.send(cid, {
                    kind = 'sop', title = 'An SOP needs your acknowledgement',
                    body = ('Version %d was released. Open it to read and acknowledge.'):format(version),
                    link = { page = 'sop', params = { id = id } },
                })
            end
        end
    end)
end

mdt.callback('bulletins.sops.release', { perm = 'sops.release' }, function(a, data)
    local id = validate.id(data.id)
    local expected = validate.int(data.expectedVersion, 0)
    if not id or not expected then return nil, 'bad_request' end
    local note = data.note == nil and '' or validate.text(data.note, 255, true)
    if not note then return nil, 'bad_request' end
    local target = { type = 'sop', id = id }
    if not mdt.can(a, 'sops.release', target) then return nil, 'no_permission' end
    if not mdt.records.envelope('sop', id) then return nil, 'not_found' end

    -- The document lock saves every open draft room of this SOP before it runs and holds edits off meanwhile:
    -- the version freezes what the editors see now, not the last autosave.
    local result, failure = mdt.docs.lock('sop', id, function()
        local row = readSop(id)
        if not row then return nil, 'not_found' end
        if row.version ~= expected then return nil, 'version_changed' end

        local html = mdt.docs.html(a, 'sop.body', id) or ''
        if html == '' then return nil, 'empty_sop' end
        local version = row.version + 1

        -- The version row's primary key settles two releases at once: the second transaction fails.
        local ok, err = mdt.records.update(a, 'sop', id, {
            { query = 'UPDATE blue_mdt_bulletins_sops SET version = ?, released_at = NOW(), released_name = ? WHERE id = ? AND version = ?', values = { version, a.name, id, row.version } },
            { query = "INSERT INTO blue_mdt_bulletins_sop_versions (sop_id, version, html, note, released_by, released_name) VALUES (?, ?, ?, NULLIF(?, ''), ?, ?)",
                values = { id, version, html, note, a.citizenid, a.name } },
        })
        if not ok then return nil, err == 'transaction_failed' and 'version_changed' or err end
        return { row = row, version = version }
    end)
    if not result then return nil, failure end
    if not mdt.can(a, 'sops.release', target, SILENT) then return nil, 'no_permission' end

    local row, version = result.row, result.version
    mdt.revisions.save(a, 'sop', id, nil, { summary = ('Version %d released'):format(version), changes = { version = { row.version, version } } })
    mdt.audit.log(a, { action = 'sops.release', record = { type = 'sop', id = id }, details = { version = version, note = note ~= '' and note or nil } })
    mdt.broadcastRecord('sop', id, 'bulletins.sopsChanged', { id = id })

    if row.requireAck == 1 or row.requireAck == true then
        local env = mdt.records.envelope('sop', id)
        announce(id, version, env and env.department)
    end

    return { version = version }
end)

mdt.callback('bulletins.sops.acknowledge', { custom = true, reason = "Records the caller's own acknowledgement after checking sops.view on the SOP." }, function(a, data)
    local id = validate.id(data.id)
    local version = validate.int(data.version, 1)
    if not id or not version then return nil, 'bad_request' end
    local target = { type = 'sop', id = id }
    if not mdt.can(a, 'sops.view', target) then return nil, 'restricted' end

    local row = readSop(id)
    if not row then return nil, 'not_found' end
    if row.version ~= version then return nil, 'version_changed' end
    if not mdt.can(a, 'sops.view', target, SILENT) then return nil, 'restricted' end

    MySQL.insert.await('INSERT IGNORE INTO blue_mdt_bulletins_sop_acks (sop_id, version, citizenid, name) VALUES (?, ?, ?, ?)', { id, version, a.citizenid, a.name })
    mdt.audit.log(a, { action = 'sops.acknowledge', record = target, details = { version = version } })
    mdt.broadcastRecord('sop', id, 'bulletins.sopsAcked', { id = id })

    return { acknowledgedAt = os.time() }
end)

-- Who acknowledged the current version, and which current members have not. Pending is every member minus
-- all of their acknowledgements (not a page of them), then paged here. The acknowledged list is everyone who
-- acknowledged, paged in SQL; `member` is false for people who have left the department since.
mdt.callback('bulletins.sops.acks', { read = true, perm = 'sops.acks' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end
    local perPage = validate.page({ perPage = data.perPage }, 50).perPage
    local pendingPage = validate.page({ page = data.pendingPage, perPage = perPage }, 50)
    local ackedPage = validate.page({ page = data.ackedPage, perPage = perPage }, 50)
    local target = { type = 'sop', id = id }
    if not mdt.can(a, 'sops.acks', target) then return nil, 'no_permission' end

    local row = readSop(id)
    if not row then return nil, 'not_found' end
    local env = mdt.records.envelope('sop', id)
    if not env then return nil, 'not_found' end
    if row.version == 0 then
        return { version = 0, members = 0, pending = validate.pageResult({}, 0, pendingPage), acknowledged = validate.pageResult({}, 0, ackedPage) }
    end

    local members = env.department and mdt.members.of({ env.department }) or {}
    local cids = {}
    for cid in pairs(members) do cids[#cids + 1] = cid end
    table.sort(cids)

    local done = {}
    for i = 1, #cids, 500 do
        local part = { table.unpack(cids, i, math.min(#cids, i + 499)) }
        for _, ack in ipairs(MySQL.query.await('SELECT citizenid FROM blue_mdt_bulletins_sop_acks WHERE sop_id = ? AND version = ? AND citizenid IN (?)', { id, row.version, part }) or {}) do
            done[ack.citizenid] = true
        end
    end

    local ackedTotal = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_bulletins_sop_acks WHERE sop_id = ? AND version = ?', { id, row.version }) or 0
    local acked = MySQL.query.await([[SELECT citizenid, name, UNIX_TIMESTAMP(acknowledged_at) AS at FROM blue_mdt_bulletins_sop_acks
        WHERE sop_id = ? AND version = ? ORDER BY acknowledged_at DESC, citizenid LIMIT ? OFFSET ?]], { id, row.version, ackedPage.perPage, ackedPage.offset }) or {}
    if not mdt.can(a, 'sops.acks', target, SILENT) then return nil, 'no_permission' end

    for _, ack in ipairs(acked) do ack.member = members[ack.citizenid] ~= nil end

    local pending = {}
    for _, cid in ipairs(cids) do
        if not done[cid] then pending[#pending + 1] = { citizenid = cid, name = members[cid].name, callsign = members[cid].callsign } end
    end
    table.sort(pending, function(x, y) return (x.name or x.citizenid) < (y.name or y.citizenid) end)
    local shown = {}
    for i = pendingPage.offset + 1, math.min(#pending, pendingPage.offset + pendingPage.perPage) do shown[#shown + 1] = pending[i] end

    return {
        version = row.version,
        members = #cids,
        pending = validate.pageResult(shown, #pending, pendingPage),
        acknowledged = validate.pageResult(acked, ackedTotal, ackedPage),
    }
end)

mdt.callback('bulletins.sops.delete', { perm = 'sops.delete' }, function(a, data)
    local id = validate.id(data.id)
    if not id then return nil, 'bad_request' end

    local row = readSop(id)
    if not row then return nil, 'not_found' end

    local readers = mdt.readers('sop', id)
    local ok, failure = mdt.records.delete(a, 'sop', id, {
        { query = 'DELETE FROM blue_mdt_bulletins_sop_acks WHERE sop_id = ?', values = { id } },
        { query = 'DELETE FROM blue_mdt_bulletins_sop_versions WHERE sop_id = ?', values = { id } },
        { query = 'DELETE FROM blue_mdt_bulletins_sops WHERE id = ?', values = { id } },
    })
    if not ok then return nil, failure end

    mdt.audit.log(a, { action = 'sops.delete', record = { type = 'sop', id = id }, details = { title = row.title, version = row.version } })
    mdt.pushActors(readers, 'bulletins.sopsChanged', { id = id, deleted = true })

    return true
end)
