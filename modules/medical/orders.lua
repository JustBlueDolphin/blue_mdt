local mdt = require 'server.mdt'
local v = mdt.validate
local M = require 'modules.medical.common'

-- The released line is the entire reply. A missing file, an unmarked warning and a
-- restricted file all look alike. The lookup cannot start a patient file.
mdt.callback('medical.warning', { perm = 'medical.alert.read', read = true }, function(a, data)
    local cid = v.citizenid(data.id)
    if not cid or not M.can(a, 'legal', 'people.view', 'person', cid)
        or not M.role(a, 'legal', 'medical.alert.read') then return nil, 'no_permission' end
    local row = MySQL.single.await([[SELECT id, citizenid, warning FROM blue_mdt_medical_files
        WHERE citizenid=? AND released=1 AND warning<>'']], { cid })
    if row and M.can(a, 'legal', 'people.view', 'person', row.citizenid)
        and M.can(a, 'legal', 'medical.alert.read', 'patient', row.id) then
        return { warning = row.warning }
    end
    return {}
end)

-- The order has the ordinary DOJ envelope. It never adds a permanent named reader
-- to the patient. A seal, explicit deny, withdrawn order or closed case ends access.
local function eligible(a, file, caseId)
    if not mdt.loaded('records') or not caseId or not file or not M.role(a, 'legal', 'medicalorders.view') then return false end
    local row = MySQL.single.await("SELECT id, number FROM blue_mdt_cases WHERE id=? AND status<>'closed'", { caseId })
    if not row or row.id ~= caseId or not M.can(a, 'legal', 'cases.view', 'case', row.id)
        or not M.can(a, 'legal', 'people.view', 'person', file.citizenid)
        or not M.can(a, 'legal', 'medicalorders.view', 'patient', file.id) then return false end
    return true, row.number
end

local function current(file, caseId)
    return MySQL.scalar.await([[SELECT id FROM blue_mdt_medical_orders
        WHERE file_id=? AND case_id=? AND withdrawn=0 ORDER BY created_at DESC LIMIT 1]], { file.id, caseId })
end

local function audit(a, file, caseId, id, action)
    mdt.audit.log(a, { action = 'medical.' .. action, result = true, record = { type = 'patient', id = file.id },
        details = { caseId = caseId, order = id, patient = file.citizenid } })
end

mdt.callback('medical.order', { perm = 'medicalorders.create' }, function(a, data)
    if not M.role(a, 'judge', 'medicalorders.create') then return nil, 'no_permission' end
    if not mdt.loaded('records') then return nil, 'integration_unavailable' end
    local file, caseId = M.file(data.id), v.id(data.caseId)
    if not eligible(a, file, caseId) then return nil, 'order_unavailable' end
    local id = M.uuid()
    if not id then return nil, 'server_error' end
    return mdt.records.lockMany({ { 'case', caseId }, { 'patient', file.id }, { 'medical_order', id } }, function()
        if current(file, caseId) then return nil, 'already_ordered' end
        local ok, err = mdt.records.create(a, 'medical_order', id, {
            { query = 'INSERT INTO blue_mdt_medical_orders (id,file_id,case_id,judge) VALUES (?,?,?,?)',
                values = { id, file.id, caseId, a.citizenid } },
        }, { check = function(actor)
            if not M.role(actor, 'judge', 'medicalorders.create') or not eligible(actor, file, caseId) then
                return false, 'order_unavailable'
            end
            return true
        end })
        if not ok then return nil, err end
        audit(a, file, caseId, id, 'order')
        mdt.revisions.save(a, 'medical_order', id, { caseId = caseId, file = file.id }, { summary = 'Disclosure ordered' })
        return true
    end)
end)

mdt.callback('medical.disclosure', { perm = 'medicalorders.view', read = true }, function(a, data)
    if not M.role(a, 'legal', 'medicalorders.view') then return nil, 'no_permission' end
    if not mdt.loaded('records') then return nil, 'integration_unavailable' end
    local file, caseId = M.file(data.id), v.id(data.caseId)
    if not eligible(a, file, caseId) then return nil, 'order_unavailable' end
    local id = current(file, caseId)
    if not id or not M.can(a, 'legal', 'medicalorders.view', 'medical_order', id) then return nil, 'order_unavailable' end
    local out = M.history(file, data)
    local ok, number = eligible(a, file, caseId)
    if not ok or current(file, caseId) ~= id or not M.can(a, 'legal', 'medicalorders.view', 'medical_order', id) then
        return nil, 'order_unavailable'
    end
    out.caseNumber = number
    out.withdraw = M.can(a, 'judge', 'medicalorders.withdraw', 'medical_order', id)
    audit(a, file, caseId, id, 'disclosure')
    return out
end)

mdt.callback('medical.withdraw', { perm = 'medicalorders.withdraw' }, function(a, data)
    if not M.role(a, 'judge', 'medicalorders.withdraw') then return nil, 'no_permission' end
    if not mdt.loaded('records') then return nil, 'integration_unavailable' end
    local file, caseId = M.file(data.id), v.id(data.caseId)
    if not eligible(a, file, caseId) then return nil, 'restricted' end
    local id = current(file, caseId)
    if not id then return nil, 'order_unavailable' end
    return mdt.records.lockMany({ { 'case', caseId }, { 'patient', file.id }, { 'medical_order', id } }, function()
        local ok, err = mdt.records.update(a, 'medical_order', id, {
            { query = 'UPDATE blue_mdt_medical_orders SET withdrawn=1 WHERE id=?', values = { id } },
        }, { action = 'withdraw', check = function(actor)
            return current(file, caseId) == id and eligible(actor, file, caseId)
                and M.can(actor, 'judge', 'medicalorders.withdraw', 'medical_order', id)
        end })
        if not ok then return nil, err end
        audit(a, file, caseId, id, 'withdraw')
        mdt.revisions.save(a, 'medical_order', id, { withdrawn = true }, { summary = 'Disclosure withdrawn' })
        return true
    end)
end)
