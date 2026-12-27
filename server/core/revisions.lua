-- Revision history for any editable record: who changed what, when, with a full snapshot to show or restore.
local audit = require 'server.core.audit'
local validate = require 'server.core.validate'

local revisions = {}

local MAX_SNAPSHOT <const> = 512 * 1024

---@class MdtRevisionOptions
---@field summary string? one line shown in the history
---@field changes table? precomputed { field = { from, to } }; otherwise diffed against the previous snapshot
---@field force boolean? save even when nothing changed

---Saves a revision. `snapshot` is the record's editable fields after the change (a flat table), or nil to
---record only `changes`. Returns the new revision number, or nil when nothing changed.
---@param actor MdtActor|table|nil
---@param recordType string
---@param recordId string|integer
---@param snapshot table?
---@param options MdtRevisionOptions?
---@return integer?
function revisions.save(actor, recordType, recordId, snapshot, options)
    options = options or {}
    recordId = tostring(recordId)

    local changes = options.changes

    if not changes and snapshot then
        local last = MySQL.scalar.await([[SELECT snapshot FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ? AND snapshot IS NOT NULL
            ORDER BY revision DESC LIMIT 1]], { recordType, recordId })

        changes = audit.diff(validate.json(last, nil), snapshot)
        if not changes and not options.force then return nil end
    end

    local encoded = snapshot and json.encode(snapshot) or nil
    if encoded and #encoded > MAX_SNAPSHOT then encoded = nil end

    local changesJson = changes and json.encode(changes) or nil
    if changesJson and #changesJson > MAX_SNAPSHOT then changesJson = json.encode({ truncated = true }) end

    MySQL.insert.await([[INSERT INTO blue_mdt_revisions (record_type, record_id, revision, author, author_name, summary, changes, snapshot)
        SELECT ?, ?, COALESCE(MAX(revision), 0) + 1, ?, ?, ?, ?, ? FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ?]], {
        recordType, recordId,
        actor and actor.citizenid or nil, actor and actor.name or nil,
        options.summary and options.summary:sub(1, 255) or nil,
        changesJson, encoded,
        recordType, recordId,
    })

    return MySQL.scalar.await('SELECT MAX(revision) FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ?', { recordType, recordId })
end

---The history of a record, newest first, without snapshots.
---@param recordType string
---@param recordId string|integer
---@param page MdtPage
---@return table[] rows
---@return integer total
function revisions.list(recordType, recordId, page)
    recordId = tostring(recordId)

    local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ?', { recordType, recordId }) or 0
    local rows = MySQL.query.await([[SELECT revision, author, author_name AS authorName, summary, changes, UNIX_TIMESTAMP(created_at) AS at
        FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ? ORDER BY revision DESC LIMIT ? OFFSET ?]], {
        recordType, recordId, page.perPage, page.offset,
    }) or {}

    for i = 1, #rows do rows[i].changes = validate.json(rows[i].changes, nil) end

    return rows, total
end

---One revision with its snapshot.
---@param recordType string
---@param recordId string|integer
---@param revision integer
---@return table?
function revisions.get(recordType, recordId, revision)
    local row = MySQL.single.await([[SELECT revision, author, author_name AS authorName, summary, changes, snapshot, UNIX_TIMESTAMP(created_at) AS at
        FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ? AND revision = ?]], { recordType, tostring(recordId), revision })

    if row then
        row.changes = validate.json(row.changes, nil)
        row.snapshot = validate.json(row.snapshot, nil)
    end

    return row
end

return revisions
