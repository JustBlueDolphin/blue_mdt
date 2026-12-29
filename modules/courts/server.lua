-- Courts: court documents (complaints to sentences) with parties, linked records, attachments and status;
-- hearings on a calendar with reminders and attendance; discovery requests from lawyers; and the public docket
-- and public documents for the civilian portal.
local mdt = require 'server.mdt'

local validate = mdt.validate
local announce = require 'modules.announce.emit'

-- Kind -> id prefix.
local DOC_KINDS <const> = {
    complaint = 'CMP', charge = 'CHG', motion = 'MOT', subpoena = 'SUB', warrant = 'WRT',
    order = 'ORD', ruling = 'RUL', verdict = 'VER', sentence = 'SEN', other = 'DOC',
}
-- Filed (and changed) only by court.rule holders.
local COURT <const> = { doj = true }
local JUDICIAL <const> = { warrant = true, order = true, ruling = true, verdict = true, sentence = true }
local DOC_STATUS <const> = { draft = true, filed = true, pending = true, granted = true, denied = true, issued = true, served = true, closed = true, withdrawn = true }
local RULED <const> = { granted = true, denied = true, issued = true }
local ROLES <const> = { defendant = true, plaintiff = true, prosecutor = true, attorney = true, judge = true, officer = true, witness = true }
-- Parties in these roles are named readers of the record (lawyers see their cases this way). Defendants,
-- plaintiffs and witnesses are not: a sealed warrant must never show to the person it names.
local READERS <const> = { prosecutor = true, attorney = true, judge = true, officer = true }
local READER_ROLES <const> = { 'prosecutor', 'attorney', 'judge', 'officer' }
local VISIBILITY <const> = { internal = true, public = true, restricted = true, sealed = true }
local HEARING_KINDS <const> = { arraignment = true, bail = true, pretrial = true, trial = true, sentencing = true, motion = true, other = true }
local HEARING_STATUS <const> = { scheduled = true, held = true, adjourned = true, cancelled = true, missed = true }
local ATTENDANCE <const> = { attended = true, missed = true, excused = true, none = true }
local REMIND_MINUTES <const> = 30
local MAX_PARTIES <const> = 20

local function perm(name, label, description, default)
    mdt.permission(name, label, description, { category = 'Courts', default = default })
end

perm('court.view', 'See court documents', 'Read court documents your department may see, and those naming you as a party.', { police = 0, doj = 0, lawyer = 0 })
perm('court.create', 'File court documents', 'File complaints, charges, motions, subpoenas and other documents.', { police = 1, doj = 0, lawyer = 0 })
perm('court.edit', 'Edit court documents', "Edit your department's court documents.", { police = 1, doj = 0, lawyer = 0 })
perm('court.delete', 'Delete court documents', "Delete your department's court documents.", { doj = 2 })
perm('court.rule', 'Issue rulings', 'File warrants, orders, rulings, verdicts and sentences, and grant or deny filings.', { doj = 1 })
perm('court.access', 'Manage court document access', 'Change who can see a court document. Filing with named parties uses it.', { police = 2, doj = 0, lawyer = 0 })
perm('court.seal', 'Seal court documents', 'See and seal sealed court documents.', { doj = 2 })
perm('court.publish', 'Publish court documents', 'Make a court document public on the justice portal.', { doj = 1 })
perm('court.request', 'Request discovery', 'Ask for the records linked to a court document.', { doj = 0, lawyer = 0 })
perm('court.discovery', 'Decide discovery', 'Approve or deny discovery requests; approving shares the records you may share.', { police = 2, doj = 1 })
perm('hearings.view', 'See hearings', 'Read the court calendar.', { police = 0, doj = 0, lawyer = 0 })
perm('hearings.create', 'Schedule hearings', 'Put hearings and trials on the calendar.', { doj = 0 })
perm('hearings.edit', 'Edit hearings', "Change your department's hearings and record attendance.", { doj = 0 })
perm('hearings.delete', 'Delete hearings', "Delete your department's hearings.", { doj = 2 })
perm('hearings.access', 'Manage hearing access', 'Change who can see a hearing.', { doj = 0 })
perm('hearings.seal', 'Seal hearings', 'See and seal sealed hearings.', { doj = 2 })
perm('hearings.publish', 'Publish hearings', 'Put a hearing on the public docket.', { doj = 0 })

mdt.upload.purpose('court.attachment', { permission = 'court.create' })

local function newId(prefix)
    return ('%s-%s-%06X'):format(prefix, os.date('%y'), math.random(0, 0xFFFFFF))
end

local function label(kind)
    return kind and (kind:sub(1, 1):upper() .. kind:sub(2)) or 'Document'
end

local function contains(list, value)
    for _, v in ipairs(list or {}) do if v == value then return true end end
    return false
end

local SILENT <const> = { silent = true }

---@return string? caseNo, string? error
local function cleanCase(value)
    if value == nil or value == '' then return nil end
    local text = validate.text(value, 32, true)
    if not text or not text:match('^[%w%-/ ]*$') then return nil, 'bad_case' end
    return text ~= '' and text:upper() or nil
end

---Parties: citizenid + role, names looked up on the server. `previous` keeps recorded attendance.
local function cleanParties(list, previous)
    if type(list) ~= 'table' or #list > MAX_PARTIES then return nil, list == nil and 'bad_request' or 'too_large' end
    local kept = {}
    for _, p in ipairs(previous or {}) do kept[p.citizenid .. ':' .. p.role] = p.attendance end
    local out, seen, cids = {}, {}, {}
    for i = 1, #list do
        local p = list[i]
        local cid = type(p) == 'table' and validate.citizenid(p.citizenid)
        local role = type(p) == 'table' and validate.enum(p.role, ROLES)
        if not cid or not role then return nil, 'bad_party' end
        local key = cid .. ':' .. role
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = { citizenid = cid, role = role, attendance = kept[key] }
            cids[#cids + 1] = cid
        end
    end
    local names = #cids > 0 and mdt.records.info('person', cids) or {}
    for _, p in ipairs(out) do
        local info = names[p.citizenid]
        if not info then return nil, 'bad_party' end
        p.name = info.title
    end
    return out
end

local function readers(parties)
    local out = {}
    for _, p in ipairs(parties) do
        if READERS[p.role] and not contains(out, p.citizenid) then out[#out + 1] = p.citizenid end
    end
    return out
end

---Links (# references). New links must be visible to the actor; links already on the record stay even when
---this actor cannot see them (their chip shows Restricted).
local function cleanLinks(a, list, previous)
    if list == nil then return previous or {} end
    if type(list) ~= 'table' or #list > 20 then return nil, 'too_large' end
    local known = {}
    for _, l in ipairs(previous or {}) do known[l.type .. ':' .. l.id] = true end
    local out, seen = {}, {}
    for i = 1, #list do
        local l = list[i]
        local def = type(l) == 'table' and type(l.type) == 'string' and mdt.records.type(l.type)
        local id = def and validate.id(l.id)
        if not id then return nil, 'bad_link' end
        local key = def.name .. ':' .. id
        if not seen[key] then
            if not known[key] and not mdt.can(a, def.permission .. '.view', { type = def.name, id = id }, SILENT) then return nil, 'bad_link' end
            seen[key] = true
            out[#out + 1] = { type = def.name, id = id }
        end
    end
    return out
end

local function cleanAttachments(list, previous)
    if list == nil then return previous or {} end
    if type(list) ~= 'table' or #list > 10 then return nil, 'too_large' end
    local out = {}
    for i = 1, #list do
        local item = list[i]
        local url = type(item) == 'table' and validate.imageUrl(item.url)
        if not url then return nil, 'bad_url' end
        out[#out + 1] = { url = url, label = validate.text(item.label or '', 60, true) or '' }
    end
    return out
end

-- Pass private helpers only to this load. No capability or state escapes through require.
local shared = {
    mdt = mdt,
    validate = validate,
    announce = announce,
    DOC_KINDS = DOC_KINDS,
    JUDICIAL = JUDICIAL,
    COURT = COURT,
    DOC_STATUS = DOC_STATUS,
    RULED = RULED,
    ROLES = ROLES,
    READER_ROLES = READER_ROLES,
    VISIBILITY = VISIBILITY,
    HEARING_KINDS = HEARING_KINDS,
    HEARING_STATUS = HEARING_STATUS,
    ATTENDANCE = ATTENDANCE,
    REMIND_MINUTES = REMIND_MINUTES,
    MAX_PARTIES = MAX_PARTIES,
    newId = newId,
    label = label,
    contains = contains,
    SILENT = SILENT,
    cleanCase = cleanCase,
    cleanParties = cleanParties,
    readers = readers,
    cleanLinks = cleanLinks,
    cleanAttachments = cleanAttachments,
}
require('modules.courts.parties')(shared)
require('modules.courts.records')(shared)
require('modules.courts.documents')(shared)
require('modules.courts.discovery')(shared)
require('modules.courts.hearings')(shared)
require('modules.courts.portal')(shared)
local scanReminders = require('modules.courts.reminders')(shared)

local partyAcl = shared.partyAcl
-- For modules/courts/test.lua.
return { readers = readers, cleanCase = cleanCase, partyAcl = partyAcl, scanReminders = scanReminders }
