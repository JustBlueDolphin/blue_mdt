local mdt = require 'server.mdt'
local v = mdt.validate
local M = require 'modules.medical.common'
local scene = require 'modules.medical.scene'
local icu = require 'modules.medical.icu'
local blood = { [''] = true }
for _, group in ipairs({ 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-' }) do blood[group] = true end

mdt.callback('medical.search', { perm = 'medical.view', read = true }, function(a, data)
    if not M.role(a, 'clinical', 'medical.view') then return nil, 'no_permission' end
    local query = M.text(data.query, 64, true)
    if not query then return nil, 'bad_request' end
    local rows
    if query == '' then
        rows = a.web and {} or scene.nearby(a.source)
    else
        local like = v.like(query)
        rows = MySQL.query.await([[SELECT citizenid AS id,
            CONCAT(JSON_VALUE(charinfo,'$.firstname'),' ',JSON_VALUE(charinfo,'$.lastname')) AS name,
            JSON_VALUE(charinfo,'$.birthdate') AS dob FROM players
            WHERE citizenid LIKE ? OR CONCAT(JSON_VALUE(charinfo,'$.firstname'),' ',JSON_VALUE(charinfo,'$.lastname')) LIKE ?
            ORDER BY citizenid=? DESC, name LIMIT 32]], { like, like, query }) or {}
    end
    local results = {}
    for _, row in ipairs(mdt.filter(a, 'medical.view', 'person', rows)) do
        if query ~= '' or scene.distance(a.source, mdt.sourceOf(row.id)) then results[#results + 1] = row end
        if #results == 12 then break end
    end
    local call = data.call ~= nil and scene.call(a, data.call) or nil
    if data.call ~= nil and not call then return nil, 'call_unavailable' end
    if not M.role(a, 'clinical', 'medical.view') then return nil, 'no_permission' end
    return { rows = results, call = call }
end)

-- First open is a write, kept separate from the repeatable read below. Serialize on the
-- canonical person as well as the fresh UUID so concurrent first opens share exactly one file.
mdt.callback('medical.open', { perm = 'medical.view' }, function(a, data)
    local cid = v.citizenid(data.id)
    if not cid or not M.role(a, 'clinical', 'medical.view') then return nil, 'no_permission' end
    local row = MySQL.single.await("SELECT citizenid, JSON_VALUE(metadata,'$.bloodtype') AS blood FROM players WHERE citizenid=?", { cid })
    if not row or not M.can(a, 'clinical', 'medical.view', 'person', row.citizenid) then return nil, 'restricted' end
    cid = row.citizenid
    local id = M.uuid()
    if not id then return nil, 'server_error' end
    return mdt.records.lockMany({ { 'person', cid }, { 'patient', id } }, function()
        local existing = M.file(cid)
        if existing then
            if not M.clinical(a, existing) then return nil, 'restricted' end
            return true
        end
        local profile = { blood = v.enum(row.blood, blood) or '' }
        local ok, err = mdt.records.create(a, 'patient', id, {
            { query = 'INSERT INTO blue_mdt_medical_files (id,citizenid,profile) VALUES (?,?,?)',
                values = { id, cid, json.encode(profile) } },
        }, { check = function(actor)
            return M.role(actor, 'clinical', 'medical.create') and M.can(actor, 'clinical', 'medical.view', 'person', cid)
        end })
        if not ok then return nil, err end
        M.log(a, { id = id }, 'create', profile)
        return true
    end)
end)

mdt.callback('medical.file', { perm = 'medical.view', read = true }, function(a, data)
    if not M.role(a, 'clinical', 'medical.view') then return nil, 'no_permission' end
    local file = M.file(data.id)
    if not M.clinical(a, file) then return nil, 'restricted' end
    local includeIcu = icu.available(a)
    local out = M.history(file, data, includeIcu)
    out.can = {}
    for _, action in ipairs({ 'edit', 'treat', 'certify', 'release', 'settle', 'access' }) do
        out.can[action] = M.clinical(a, file, action) == true
    end
    if includeIcu then
        out.icu = icu.status(file.id)
        out.can.icuAdmit = not out.icu.active and M.clinical(a, file, 'icu_admit') == true
        out.can.icuStepdown = out.icu.active and M.clinical(a, file, 'icu_stepdown') == true
        if not icu.available(a) then return nil, 'restricted' end
    end
    if out.can.access then out.record = file.id end -- the MDT's own access dialog asks for the record
    if not M.clinical(a, file) then return nil, 'restricted' end
    out.scene = scene.observe(a, file.citizenid)
    mdt.audit.log(a, { action = 'medical.open', record = { type = 'patient', id = file.id } })
    return out
end)

local function profileInput(data)
    local profile = { blood = v.enum(data.blood, blood) }
    if not profile.blood then return end
    for key, max in pairs({ allergies = 320, conditions = 320, medicine = 320, contact = 160 }) do
        profile[key] = M.text(data[key], max, true)
        if not profile[key] then return end
    end
    for key, max in pairs({ height = 300, weight = 600 }) do
        if data[key] ~= nil and data[key] ~= '' then
            profile[key] = v.int(data[key], 1, max)
            if not profile[key] then return end
        end
    end
    return profile
end

mdt.callback('medical.save', { perm = 'medical.edit' }, function(a, data)
    if not M.role(a, 'clinical', 'medical.edit') then return nil, 'no_permission' end
    local file = M.file(data.id)
    if not M.clinical(a, file, 'edit') then return nil, 'restricted' end
    local profile, warning = profileInput(data), M.text(data.warning, 180, true)
    local version = v.int(data.version, 1, 4294967295)
    if not profile or not warning or warning:find('[\r\n]') or not version or type(data.released) ~= 'boolean'
        or (data.released and warning == '') then return nil, 'bad_request' end
    return M.write(a, file, 'edit', {
        { query = [[UPDATE blue_mdt_medical_files SET profile=?, warning=?, released=?, version=version+1 WHERE id=?]],
            values = { json.encode(profile), warning, data.released and 1 or 0, file.id } },
    }, { profile = profile, warning = warning, released = data.released }, function(actor)
        local latest = M.file(file.citizenid)
        if not latest or latest.id ~= file.id or version ~= latest.version then return false, 'file_changed' end
        -- Editing an already visible warning is a new release. A junior cannot publish by
        -- changing the text while leaving the old switch on. Taking it down is always safe.
        if data.released and (not v.bool(latest.released) or latest.warning ~= warning)
            and not M.clinical(actor, latest, 'release') then return false, 'no_permission' end
        return true
    end)
end)
