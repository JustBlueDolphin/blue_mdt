-- Made with AI. Intensive care is private to on-duty clinicians. It does not move a character or a bed.
local mdt = require 'server.mdt'
local M = require 'modules.medical.common'
local v = mdt.validate
local icu = {}

function icu.available(a)
    return M.role(a, 'clinical', 'medical.search') and M.role(a, 'clinical', 'medical.view')
        and M.role(a, 'clinical', 'medical.icu')
end

function icu.status(fileId)
    local row = MySQL.single.await([[SELECT version, active, reason, signed_by AS clinician,
        UNIX_TIMESTAMP(changed_at) AS at FROM blue_mdt_medical_icu WHERE file_id=?]], { fileId })
    if not row then return { active = false, version = 0 } end
    row.active = v.bool(row.active)
    return row
end

-- Board and dashboard share the same two policy checks. The dashboard does not
-- even select a reason or clinician. Recheck both batches after the paged query.
local function current(a, page)
    if not icu.available(a) then return nil, 'no_permission' end
    local joins, policy, args = M.patientScope(a)
    local base = ' FROM blue_mdt_medical_icu i JOIN blue_mdt_medical_files f ON f.id=i.file_id'
        .. joins .. ' WHERE i.active=1 AND ' .. policy
    local total = page and (MySQL.scalar.await('SELECT COUNT(*)' .. base, args) or 0)
    local fields = [[SELECT f.id AS fileId, f.citizenid AS id, UNIX_TIMESTAMP(i.changed_at) AS at,
        TRIM(CONCAT_WS(' ', JSON_VALUE(c.charinfo,'$.firstname'), JSON_VALUE(c.charinfo,'$.lastname'))) AS name]]
    if page then fields = fields .. ', i.reason, i.signed_by AS clinician' end
    args[#args + 1] = page and page.perPage or 6
    args[#args + 1] = page and page.offset or 0
    -- The projection and predicates are fixed server SQL. All values are bound.
    -- qbx-lint: disable-next-line security/sql-concatenation
    local rows = MySQL.query.await(fields .. base .. ' ORDER BY i.changed_at DESC, i.file_id DESC LIMIT ? OFFSET ?', args) or {}
    rows = mdt.filter(a, 'medical.view', 'patient', rows, 'fileId')
    rows = mdt.filter(a, 'medical.view', 'person', rows)
    if not icu.available(a) then return nil, 'no_permission' end
    for _, row in ipairs(rows) do
        row.fileId = nil
        row.name = v.text(row.name, 128) or row.id
    end
    return rows, total
end

function icu.work(a)
    local rows = current(a)
    if not rows or #rows == 0 then return end
    local items = {}
    for i, row in ipairs(rows) do
        items[i] = { id = row.id, title = row.name, note = os.date('Admitted %d %b %H:%M', row.at) }
    end
    return { type = 'icu', label = 'Current ICU', items = items }
end

mdt.callback('medical.icu.list', { perm = 'medical.icu', read = true }, function(a, data)
    local page = v.page({ page = data.page, perPage = 12 }, 12)
    local rows, total = current(a, page)
    if not rows then return nil, total end
    mdt.audit.log(a, { action = 'medical.icu_board', result = true })
    return v.pageResult(rows, total, page)
end)

local function refresh(file)
    local patient = mdt.records.envelope('patient', file.id)
    local person = mdt.records.envelope('person', file.citizenid)
    if not patient or not person then return end
    local quiet = { silent = true, nowatch = true }
    mdt.broadcast('medical.icu.changed', {}, function(viewer)
        return icu.available(viewer) and mdt.can(viewer, 'medical.view', patient, quiet)
            and mdt.can(viewer, 'medical.view', person, quiet)
    end)
end

local function transition(a, data, admit)
    local action = admit and 'icu_admit' or 'icu_stepdown'
    if not icu.available(a) or not M.role(a, 'clinical', 'medical.' .. action) then return nil, 'no_permission' end
    local version = v.int(data.version, 0, 4294967294)
    local reason = M.text(data.reason, 320)
    if not version or not reason or utf8.len(reason) < 3 then return nil, 'bad_request' end
    local file = M.file(data.id)
    if not file or not M.clinical(a, file, action) then return nil, 'restricted' end
    local signature = v.text(a.name, 100) or a.citizenid
    local details = { active = admit, reason = reason, version = version + 1 }
    -- Both updates commit together. M.write holds the patient lock across the
    -- version read, the final permission checks, the commit and the audit entry.
    local ok, err = M.write(a, file, action, {
        { query = [[INSERT INTO blue_mdt_medical_icu (file_id,version,active,reason,signed_by)
            VALUES (?,?,?,?,?) ON DUPLICATE KEY UPDATE version=VALUES(version), active=VALUES(active),
                reason=VALUES(reason), signed_by=VALUES(signed_by), changed_at=CURRENT_TIMESTAMP]],
            values = { file.id, version + 1, admit and 1 or 0, reason, signature } },
        { query = [[INSERT INTO blue_mdt_medical_entries
            (file_id,kind,clinician,signed_by,service,details,minutes,bill) VALUES (?,?,?,?,?,?,?,?)]],
            values = { file.id, 'icu', a.citizenid, signature, a.job, json.encode(details), 0, 0 } },
    }, { kind = 'icu', details = details }, function(actor)
        local latest = icu.status(file.id)
        if not icu.available(actor) then return false, 'no_permission' end
        if latest.version ~= version or latest.active == admit then return false, 'icu_changed' end
        return true
    end)
    if not ok then return nil, err end
    refresh(file)
    return true
end

mdt.callback('medical.icu.admit', { perm = 'medical.icu_admit' }, function(a, data)
    return transition(a, data, true)
end)
mdt.callback('medical.icu.stepdown', { perm = 'medical.icu_stepdown' }, function(a, data)
    return transition(a, data, false)
end)

return icu
