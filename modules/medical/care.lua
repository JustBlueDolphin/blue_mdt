local mdt = require 'server.mdt'
local v = mdt.validate
local M = require 'modules.medical.common'
local scene = require 'modules.medical.scene'

local known = {}
for _, part in ipairs(scene.parts) do known[part] = true end

local function findings(raw)
    if type(raw) ~= 'table' then return end
    local out = {}
    for key, level in pairs(raw) do
        if not known[key] or not v.int(level, 1, 4) then return end
        out[key] = v.int(level, 1, 4)
    end
    return out
end

local function append(a, file, action, kind, details, check)
    local values = { file.id, kind, a.citizenid, v.text(a.name, 100) or a.citizenid, a.job,
        json.encode(details), details.minutes or 0, details.bill or 0 }
    return M.write(a, file, action, {
        { query = [[INSERT INTO blue_mdt_medical_entries
            (file_id,kind,clinician,signed_by,service,details,minutes,bill) VALUES (?,?,?,?,?,?,?,?)]],
            values = values },
    }, { kind = kind, details = details }, function(actor)
        if check then
            local ok, err = check(actor)
            if not ok then return false, err end
            values[6] = json.encode(details)
        end
        return true
    end)
end

mdt.callback('medical.treat', { perm = 'medical.treat' }, function(a, data)
    if not M.role(a, 'clinical', 'medical.treat') then return nil, 'no_permission' end
    local file = M.file(data.id)
    if not M.clinical(a, file, 'treat') then return nil, 'restricted' end
    local details = {
        location = M.text(data.location, 120), injuries = findings(data.injuries), bleed = v.int(data.bleed, 0, 4),
        findings = M.text(data.findings, 320, true), treatment = M.text(data.treatment, 500),
        medicine = M.text(data.medicine, 200, true), minutes = v.int(data.minutes, 0, 1440),
        bill = v.int(data.bill, 0, 1000000),
        outcome = v.enum(data.outcome, { treated = true, admitted = true, referred = true, dead = true }),
    }
    if not details.location or not details.injuries or not details.bleed or not details.findings or not details.treatment
        or not details.medicine or not details.minutes or not details.bill or not details.outcome
        or type(data.near) ~= 'boolean' then return nil, 'bad_request' end
    return append(a, file, 'treat', 'treatment', details, function(actor)
        if data.call ~= nil then
            details.call = scene.call(actor, data.call)
            if not details.call then return false, 'call_unavailable' end
        end
        -- The clinician can correct the map. Keep the live reading distinct from those
        -- findings and never label a manual entry or a lost patient as a server reading.
        if data.near then
            local sample = scene.observe(actor, file.citizenid)
            if not sample.near then return false, 'patient_left' end
            details.observed = { injuries = sample.injuries, bleed = sample.bleed }
        end
        return true
    end)
end)

mdt.callback('medical.paper', { perm = 'medical.certify' }, function(a, data)
    if not M.role(a, 'clinical', 'medical.certify') then return nil, 'no_permission' end
    local file = M.file(data.id)
    if not M.clinical(a, file, 'certify') then return nil, 'restricted' end
    local kind = v.enum(data.kind, { work = true, drive = true, weapon = true, death = true })
    local notes = M.text(data.notes, 500, kind ~= 'death')
    local result = kind == 'death' and 'deceased' or v.enum(data.result, { fit = true, unfit = true })
    local version = v.int(data.version, 1, 4294967295)
    if not kind or not notes or not result or not version then return nil, 'bad_request' end
    return append(a, file, 'certify', 'certificate', { purpose = kind, result = result, notes = notes }, function()
        local latest = M.file(file.citizenid)
        if not latest or latest.id ~= file.id or latest.version ~= version then return false, 'file_changed' end
        return true
    end)
end)

-- An annotation of payment already made. No debit, invoice creation or society deposit.
mdt.callback('medical.settle', { perm = 'medical.settle' }, function(a, data)
    if not M.role(a, 'clinical', 'medical.settle') then return nil, 'no_permission' end
    local file, id = M.file(data.id), v.int(data.entry, 1, 9007199254740991)
    if not id then return nil, 'bad_request' end
    if not M.clinical(a, file, 'settle') then return nil, 'restricted' end
    return M.write(a, file, 'settle', {
        { query = 'UPDATE blue_mdt_medical_entries SET settled=1 WHERE id=? AND file_id=? AND settled=0',
            values = { id, file.id } },
    }, { entry = id, settled = true }, function()
        local exists = MySQL.scalar.await([[SELECT id FROM blue_mdt_medical_entries
            WHERE id=? AND file_id=? AND bill>0 AND settled=0]], { id, file.id })
        return exists ~= nil, 'bill_changed'
    end)
end)

-- Only signed stay entries are kept. The board supplies all occupancy and timing.
mdt.callback('medical.stay', { perm = 'medical.treat' }, function(a, data)
    if not M.role(a, 'clinical', 'medical.treat') or not M.role(a, 'clinical', 'medical.beds') then return nil, 'no_permission' end
    local file = M.file(data.id)
    if not M.clinical(a, file, 'treat') then return nil, 'restricted' end
    local stay = scene.stay(file.citizenid, data)
    if not stay then return nil, 'bed_changed' end
    return append(a, file, 'treat', 'stay', stay, function(actor)
        if not M.role(actor, 'clinical', 'medical.beds') or not scene.stay(file.citizenid, stay) then
            return false, 'bed_changed'
        end
        return true
    end)
end)

mdt.callback('medical.beds', { perm = 'medical.beds', read = true }, function(a)
    if not M.role(a, 'clinical', 'medical.beds') or not M.role(a, 'clinical', 'medical.view') then return nil, 'no_permission' end
    local board = scene.beds()
    if not board then return nil, 'beds_unavailable' end
    local rows, cids = {}, {}
    for _, h in ipairs(board) do
        for _, bed in ipairs(h.beds) do
            local row = { hospital = h.id, label = h.label, index = bed.index, occupied = bed.patient ~= nil }
            if bed.patient and v.citizenid(bed.patient.citizenid) then
                row.patient, row.since = bed.patient, bed.since
                cids[#cids + 1] = row.patient.citizenid
            end
            rows[#rows + 1] = row
        end
    end
    local files = {}
    if #cids > 0 then
        local list = MySQL.query.await([[SELECT f.id, f.citizenid, e.signed_by AS clinician, e.details
            FROM blue_mdt_medical_files f LEFT JOIN blue_mdt_medical_entries e ON e.id=(
                SELECT MAX(s.id) FROM blue_mdt_medical_entries s WHERE s.file_id=f.id AND s.kind='stay')
            WHERE f.citizenid IN (?)]], { cids }) or {}
        for _, file in ipairs(list) do files[file.citizenid] = file end
    end
    for _, row in ipairs(rows) do
        local cid = row.patient and row.patient.citizenid
        if cid then
            local file = files[cid]
            if not M.can(a, 'clinical', 'medical.view', 'person', cid)
                or (file and not M.clinical(a, file)) or not mdt.sourceOf(cid) then
                row.patient, row.since = nil, nil
            elseif file then
                local entry = v.json(file.details, {})
                if entry.hospital == row.hospital and entry.index == row.index and entry.since == row.since then
                    row.clinician = file.clinician
                end
            end
        end
    end
    if not M.role(a, 'clinical', 'medical.beds') then return nil, 'no_permission' end
    return { rows = rows }
end)
