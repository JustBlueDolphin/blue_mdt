-- Medical records for the on-duty Qbox services. Made with AI.
local mdt = require 'server.mdt'
local function permission(name, label, defaults)
    mdt.permission(name, label, label .. '.', { category = 'Medical', default = defaults })
end

permission('medical.search', 'Open Medical', { ems = 0, police = 0, doj = 0 })
permission('medical.view', 'Read patient files and current injuries', { ems = 0 })
permission('medical.create', 'Start a patient file', { ems = 0 })
permission('medical.edit', 'Update patient details and warnings', { ems = 1 })
permission('medical.release', 'Release warnings to police and DOJ', { ems = 2 })
permission('medical.treat', 'Record care and take responsibility for a stay', { ems = 1 })
permission('medical.certify', 'Sign medical and death certificates', { ems = 2 })
permission('medical.settle', 'Record payment of a bill', { ems = 1 })
permission('medical.beds', 'See the hospital bed board', { ems = 0 })
permission('medical.stats', 'See service figures', { ems = 4 })
permission('medical.icu', 'View the ICU board and patient ICU history', { ems = 0 })
permission('medical.icu_admit', 'Admit patients to intensive care', { ems = 1 })
permission('medical.icu_stepdown', 'Discharge patients from intensive care', { ems = 2 })
permission('medical.access', 'Manage patient file access', { ems = 4 })
permission('medical.seal', 'Seal and read sealed patient files', { ems = 4 })
permission('medical.alert.read', 'Read released warnings', { police = 0, doj = 0 })
permission('medicalorders.view', 'Read court-ordered files for an open case', { police = 0, doj = 0 })
permission('medicalorders.create', 'Order disclosure for an open case', { doj = 2 })
permission('medicalorders.withdraw', 'Withdraw a disclosure order', { doj = 2 })
permission('medicalorders.access', 'Restrict a disclosure order')
permission('medicalorders.seal', 'Seal a disclosure order')

-- Qbox characters have no owning department. Keep a real envelope for each file, but use
-- the same ownerless stewardship as person, so both clinical services can write. No generic
-- chip title or revision API should expose clinical details to unrelated department admins.
mdt.record('patient', {
    permission = 'medical', label = 'Patient file', stewards = { 'ems' },
    info = function() return {} end,
    hideRevisions = function() return true end,
    envelopes = function(ids)
        local out = {}
        local rows = MySQL.query.await([[SELECT f.id FROM blue_mdt_medical_files f
            JOIN players p ON p.citizenid=f.citizenid
            JOIN blue_mdt_records r ON r.record_type='patient' AND r.record_id=f.id
            WHERE f.id IN (?)]], { ids })
        for _, row in ipairs(rows or {}) do out[row.id] = {} end
        return out
    end,
})
mdt.record('medical_order', {
    permission = 'medicalorders', label = 'Medical disclosure order',
    info = function() return {} end, hideRevisions = function() return true end,
})

require 'modules.medical.files'
require 'modules.medical.care'
require 'modules.medical.orders'
require 'modules.medical.figures'
