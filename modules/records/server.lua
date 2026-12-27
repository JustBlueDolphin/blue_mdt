-- Records: incident reports, cases and evidence with its chain of custody.
-- Access, tags and history are the foundation's generic envelope (records.access/setAccess/setTags/revisions).
local mdt = require 'server.mdt'

local common = require 'modules.records.common'

local validate = mdt.validate

local function perm(name, label, description, default)
    mdt.permission(name, label, description, { category = 'Records', default = default })
end

perm('reports.view', 'See reports', 'Open and list incident reports the department may see.', { police = 0, doj = 0 })
perm('reports.create', 'Write reports', 'Start new incident reports.', { police = 0 })
perm('reports.edit', 'Edit reports', 'Change reports owned by the department: text, people, charges, evidence.', { police = 0 })
perm('reports.approve', 'Approve reports', 'Approve or return submitted reports, and reopen approved ones. Never your own approval.', { police = 2 })
perm('reports.delete', 'Delete reports', 'Delete reports owned by the department.', { police = 3 })
perm('reports.access', 'Manage report access', 'Restrict reports to departments, ranks, roles or people, and change their tags ACL.', { police = 2 })
perm('reports.seal', 'Seal reports', 'See sealed reports and seal or unseal them.', { police = 3 })
perm('reports.publish', 'Publish reports', 'Make reports public.')

perm('cases.view', 'See cases', 'Open and list cases the department may see.', { police = 0, doj = 0 })
perm('cases.create', 'Open cases', 'Open new cases.', { police = 1 })
perm('cases.edit', 'Edit cases', 'Change cases owned by the department: status, officers, reports, attachments.', { police = 1 })
perm('cases.delete', 'Delete cases', 'Delete cases owned by the department.', { police = 3 })
perm('cases.access', 'Manage case access', 'Restrict cases to departments, ranks, roles or people.', { police = 2 })
perm('cases.seal', 'Seal cases', 'See sealed cases and seal or unseal them.', { police = 3 })
perm('cases.publish', 'Publish cases', 'Make cases public.')

perm('evidence.view', 'See evidence', 'Open and list evidence and its chain of custody.', { police = 0, doj = 0 })
perm('evidence.create', 'Log evidence', 'Log new evidence.', { police = 0 })
perm('evidence.edit', 'Edit evidence', 'Change evidence owned by the department: details, photos, links.', { police = 0 })
perm('evidence.transfer', 'Transfer evidence', 'Move evidence between officers and lockers, release or destroy it.', { police = 0 })
perm('evidence.delete', 'Delete evidence', 'Delete evidence entries logged by mistake. The custody log is kept.', { police = 3 })
perm('evidence.access', 'Manage evidence access', 'Restrict evidence to departments, ranks, roles or people.', { police = 2 })
perm('evidence.seal', 'Seal evidence', 'See sealed evidence and seal or unseal it.', { police = 3 })
perm('evidence.publish', 'Publish evidence', 'Make evidence public.')
perm('evidence.lockers', 'Manage evidence lockers', 'Add, rename and retire the evidence lockers of the department.', { police = 3 })

mdt.upload.purpose('case.attachment', { permission = 'cases.edit' })
mdt.upload.purpose('evidence.photo', { permission = 'evidence.edit' })

-- The narrative is editable only while the report is a draft or returned (common.reportContent); submit,
-- approve, return and reopen run inside mdt.docs.lock so no in-flight edit lands across them.
mdt.doc('report.body', { label = 'Report', record = 'report', view = 'reports.view', edit = 'reports.edit',
    canEdit = function(_, id) return common.reportContent(id) end })
mdt.doc('case.summary', { label = 'Case summary', record = 'case', view = 'cases.view', edit = 'cases.edit' })
mdt.doc('evidence.notes', { label = 'Evidence notes', record = 'evidence', view = 'evidence.view', edit = 'evidence.edit' })

---Chip titles and '#' search for one of the record tables.
---@param tableName string
---@param recordType string
---@param permission string
---@param label string
---@param extra string? another LIKE column searched
local function reference(tableName, recordType, permission, label, extra)
    local function info(ids)
        local out = {}
        -- Only fixed fragments (table constants, mdt.sqlFilter) are formatted in; every value is a ? parameter.
        -- qbx-lint: disable-next-line security/sql-concatenation
        for _, row in ipairs(MySQL.query.await(('SELECT id, number, title FROM %s WHERE id IN (?)'):format(tableName), { ids }) or {}) do
            out[row.id] = { title = row.title, subtitle = ('%s #%d'):format(label, row.number) }
        end
        return out
    end

    local function search(a, query, limit)
        local policy, policyParams = mdt.sqlFilter(a, permission .. '.view', recordType, 'r')
        local like = validate.like(query)
        local number = validate.int(query:match('^#?(%d+)$'), 1) or 0
        local params = { recordType, like, number }
        local match = 'x.title LIKE ? OR x.number = ?'
        if extra then
            match = match .. (' OR x.%s LIKE ?'):format(extra)
            params[#params + 1] = like
        end
        for _, v in ipairs(policyParams) do params[#params + 1] = v end
        params[#params + 1] = limit
        -- Only fixed fragments (table constants, mdt.sqlFilter) are formatted in; every value is a ? parameter.
        -- qbx-lint: disable-next-line security/sql-concatenation
        local rows = MySQL.query.await(('SELECT x.id, x.number, x.title FROM %s x JOIN blue_mdt_records r ON r.record_type = ? AND r.record_id = x.id WHERE (%s) AND %s ORDER BY x.number DESC LIMIT ?')
            :format(tableName, match, policy), params) or {}
        local out = {}
        for i, row in ipairs(rows) do out[i] = { id = row.id, title = row.title, subtitle = ('%s #%d'):format(label, row.number) } end
        return out
    end

    return info, search
end

local reportInfo, reportSearch = reference('blue_mdt_reports', 'report', 'reports', 'Report')
mdt.record('report', {
    label = 'Incident report', permission = 'reports', prefix = '#', icon = 'file', colour = '#ffa94d',
    route = { page = 'report', param = 'id' }, info = reportInfo, search = reportSearch,
})

local caseInfo, caseSearch = reference('blue_mdt_cases', 'case', 'cases', 'Case')
mdt.record('case', {
    label = 'Case', permission = 'cases', prefix = '#', icon = 'folder', colour = '#b197fc',
    route = { page = 'case', param = 'id' }, info = caseInfo, search = caseSearch,
})

local evidenceInfo, evidenceSearch = reference('blue_mdt_evidence', 'evidence', 'evidence', 'Evidence', 'serial')
mdt.record('evidence', {
    label = 'Evidence', permission = 'evidence', prefix = '#', icon = 'box', colour = '#69db7c',
    route = { page = 'evidence_item', param = 'id' }, info = evidenceInfo, search = evidenceSearch,
})

-- Reports this week (the last 7 days) against the 7 days before, under the viewer's exact access policy.
mdt.stats.provide('reports.week', function(a)
    local policy, policyParams = mdt.sqlFilter(a, 'reports.view', 'report', 'r')
    local params = { 'report' }
    for _, v in ipairs(policyParams) do params[#params + 1] = v end
    local base = ' FROM blue_mdt_reports x JOIN blue_mdt_records r ON r.record_type = ? AND r.record_id = x.id WHERE '
    local row = MySQL.single.await([[SELECT COALESCE(SUM(x.created_at >= NOW() - INTERVAL 7 DAY), 0) AS current,
        COALESCE(SUM(x.created_at < NOW() - INTERVAL 7 DAY), 0) AS previous]] .. base .. 'x.created_at >= NOW() - INTERVAL 14 DAY AND ' .. policy, params) or {}
    local pending = 0
    if mdt.can(a, 'reports.approve', nil, { silent = true }) then
        pending = tonumber(MySQL.scalar.await("SELECT COUNT(*)" .. base .. "x.status = 'submitted' AND " .. policy, params)) or 0
    end
    return {
        value = tonumber(row.current) or 0,
        previous = tonumber(row.previous) or 0,
        hint = pending > 0 and ('%d awaiting approval'):format(pending) or nil,
    }
end, 'reports.view')

require 'modules.records.templates'
require 'modules.records.shortcuts'
require 'modules.records.reports'
require 'modules.records.cases'
require 'modules.records.evidence'
