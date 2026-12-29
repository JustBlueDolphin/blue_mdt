-- Legislation: bills (rich text plus structured charges) go draft -> review -> vote -> passed -> enacted,
-- or rejected. Enacting writes a new law version and its penal code rows (blue_mdt_legislation_charges, the
-- table the people module reads). Laws keep every version; amend and repeal never delete history.
local mdt = require 'server.mdt'

local validate = mdt.validate
-- Writes no player authorises (closing a vote at its deadline). Kept local: never reachable from callbacks.
local system = mdt.system()
local SILENT <const> = { silent = true }

local CLASSES <const> = { felony = true, misdemeanor = true, infraction = true }
local KINDS <const> = { new = true, amend = true, repeal = true }
local CHOICES <const> = { yes = true, no = true, abstain = true }
local STATUSES <const> = { draft = true, review = true, vote = true, passed = true, enacted = true, rejected = true, withdrawn = true, open = true }
local MAX_CHARGES <const> = 200
local MAX_VOTERS <const> = 200
-- The latest DATETIME FROM_UNIXTIME accepts: "still in force with no repeal scheduled".
local OPEN_ENDED <const> = 2147483647
local CURRENT <const> = 'c.effective_at <= NOW() AND (c.repealed_at IS NULL OR c.repealed_at > NOW())'

local function perm(name, label, description, default)
    mdt.permission(name, label, description, { category = 'Legislation', default = default })
end

perm('laws.view', 'See laws', 'Read laws and the penal code, and link them with #.', { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 })
perm('laws.create', 'Create laws', 'Enact a bill that creates a new law (with bills.enact).', { doj = 2 })
perm('laws.edit', 'Amend laws', 'Enact a bill that amends or repeals a law (with bills.enact).', { doj = 2 })
perm('laws.publish', 'Publish laws', 'Enacted laws are public; needed to enact a new law.', { doj = 2 })
perm('laws.access', 'Manage law access', 'Change who can see a law.', { doj = 2 })
perm('laws.seal', 'Seal laws', 'See and seal sealed laws.', nil)
perm('bills.view', 'See bills', 'Read bills and their votes.', { doj = 0 })
perm('bills.create', 'Draft bills', 'Start a new bill, amendment or repeal.', { doj = 1 })
perm('bills.edit', 'Edit bills', "Edit draft bills of your department and take them through the process.", { doj = 1 })
perm('bills.delete', 'Delete bills', 'Delete draft, withdrawn or rejected bills.', { doj = 2 })
perm('bills.review', 'Review bills', 'Send a bill to the vote, return it, reject it or close a vote early.', { doj = 2 })
perm('bills.vote', 'Vote on bills', 'Cast a vote when you are one of the bill\'s voters.', { doj = 1 })
perm('bills.enact', 'Enact bills', 'Sign a passed bill into law with an effective date.', { doj = 2 })
perm('bills.access', 'Manage bill access', 'Change who can see a bill.', { doj = 2 })
perm('bills.seal', 'Seal bills', 'See and seal sealed bills.', nil)
perm('bills.publish', 'Publish bills', 'Make a bill public.', { doj = 2 })
perm('legislation.manage', 'Set up the bill process', 'Choose whether bills need review, and the default voters, quorum, majority and vote length.', { doj = 2 })

---@param prefix string
---@return string
local function newId(prefix)
    return ('%s-%s-%06X'):format(prefix, os.date('%y'), math.random(0, 0xFFFFFF))
end

-- Settings (one JSON row). Defaults apply until someone with legislation.manage saves them.
local DEFAULTS <const> = { review = true, quorum = 50, majority = 50, voteHours = 48 }

local function cleanSettings(input)
    input = type(input) == 'table' and input or {}
    local role = validate.int(input.voterRole, 1)
    return {
        review = input.review == nil and DEFAULTS.review or validate.bool(input.review),
        quorum = validate.int(input.quorum, 0, 100) or DEFAULTS.quorum,
        majority = validate.int(input.majority, 50, 99) or DEFAULTS.majority,
        voteHours = validate.int(input.voteHours, 1, 720) or DEFAULTS.voteHours,
        voterRole = role and mdt.directory.role(role) and role or nil,
    }
end

local initialSettings = cleanSettings(validate.json(MySQL.scalar.await('SELECT `value` FROM blue_mdt_legislation_settings WHERE `key` = ?', { 'process' }), {}))

---@param c any
---@return table?
local function cleanCharge(c)
    if type(c) ~= 'table' then return nil end
    local code = validate.text(c.code, 24)
    local title = validate.text(c.title, 160)
    local class = validate.enum(c.class, CLASSES)
    local fine = validate.int(c.fine or 0, 0, 10000000)
    local jail = validate.int(c.jail or 0, 0, 10000)
    local points = validate.int(c.points or 0, 0, 100)
    local description = validate.text(c.description or '', 1000, true)
    if not (code and code:match('^[%w%.%- ]+$') and title and class and fine and jail and points and description) then return nil end
    return { code = code:upper(), title = title, class = class, fine = fine, jail = jail, points = points, description = description ~= '' and description or nil }
end

---@param list any
---@return table[]? charges
---@return string? error
local function cleanCharges(list)
    if list == nil then return {} end
    if type(list) ~= 'table' then return nil, 'bad_request' end
    if #list > MAX_CHARGES then return nil, 'too_large' end
    local out, seen = {}, {}
    for i = 1, #list do
        local c = cleanCharge(list[i])
        if not c then return nil, 'bad_charge' end
        if seen[c.code] then return nil, 'duplicate_code' end
        seen[c.code] = true
        out[#out + 1] = c
    end
    return out
end

local function cleanVoters(input)
    input = type(input) == 'table' and input or {}
    if input.mode == 'role' then
        local role = validate.int(input.role, 1)
        return { mode = 'role', role = role and mdt.directory.role(role) and role or nil }
    end
    if type(input.people) == 'table' and #input.people > MAX_VOTERS then return nil end
    return { mode = 'people', people = validate.list(input.people, MAX_VOTERS, validate.citizenid) }
end

---Charge codes in `codes` that another law has in force at `from` or later. A repeal scheduled for a later
---date keeps its code reserved until that date, so two laws never define the same code at the same time.
---@param codes string[]
---@param lawId string?
---@param from integer? unix time the new charges take effect (default now)
---@return string? code
local function takenCode(codes, lawId, from)
    if #codes == 0 then return nil end
    return MySQL.scalar.await([[SELECT code FROM blue_mdt_legislation_charges WHERE code IN (?) AND (law_id IS NULL OR law_id <> ?)
        AND (repealed_at IS NULL OR repealed_at > FROM_UNIXTIME(?)) LIMIT 1]], { codes, lawId or '', from or os.time() })
end

local function codesOf(charges)
    local out = {}
    for i, c in ipairs(charges) do out[i] = c.code end
    return out
end

local BILL_FIELDS <const> = [[id, title, kind, law_id, status, draft_revision, charges, voters, quorum, majority, vote_hours, electorate, vote_html,
    UNIX_TIMESTAMP(vote_opened_at) AS openedAt, UNIX_TIMESTAMP(vote_deadline) AS deadline, result, UNIX_TIMESTAMP(decided_at) AS decidedAt,
    law_version, origin, return_reason, created_by, created_name, UNIX_TIMESTAMP(created_at) AS createdAt, UNIX_TIMESTAMP(updated_at) AS updatedAt]]

local function loadBill(id)
    return MySQL.single.await('SELECT ' .. BILL_FIELDS .. ' FROM blue_mdt_legislation_bills WHERE id = ?', { id })
end

local function snapshot(bill)
    return {
        title = bill.title, status = bill.status, charges = validate.json(bill.charges, {}), voters = validate.json(bill.voters, {}),
        quorum = bill.quorum, majority = bill.majority, voteHours = bill.vote_hours,
    }
end

local function changed(id)
    mdt.broadcastRecord('bill', id, 'legislation.changed', { id = id }) -- record-scoped (records review 3, N2)
end

---Every charge row of a law (history included), or only the live ones (not repealed or scheduled to be).
local function chargeRows(lawId, liveOnly)
    return MySQL.query.await([[SELECT id, code, title, class, fine, jail_months AS jail, points, description, law_version AS version,
        UNIX_TIMESTAMP(effective_at) AS effectiveAt, UNIX_TIMESTAMP(repealed_at) AS repealedAt
        FROM blue_mdt_legislation_charges WHERE law_id = ? AND (? = 0 OR repealed_at IS NULL) ORDER BY code, effective_at LIMIT 1000]], { lawId, liveOnly and 1 or 0 }) or {}
end

-- Pass private helpers only to this load. No capability or state escapes through require.
local shared = {
    mdt = mdt,
    COURT = { doj = true }, -- every department may propose a law, only justice puts it in force
    validate = validate,
    system = system,
    SILENT = SILENT,
    CLASSES = CLASSES,
    KINDS = KINDS,
    CHOICES = CHOICES,
    STATUSES = STATUSES,
    MAX_VOTERS = MAX_VOTERS,
    OPEN_ENDED = OPEN_ENDED,
    CURRENT = CURRENT,
    newId = newId,
    cleanSettings = cleanSettings,
    initialSettings = initialSettings,
    cleanCharges = cleanCharges,
    cleanVoters = cleanVoters,
    takenCode = takenCode,
    codesOf = codesOf,
    loadBill = loadBill,
    snapshot = snapshot,
    changed = changed,
    chargeRows = chargeRows,
}
require('modules.legislation.records')(shared)
require('modules.legislation.laws')(shared)
require('modules.legislation.voting')(shared)
require('modules.legislation.handover')(shared)
require('modules.legislation.enactment')(shared)
require('modules.legislation.bills')(shared)
require('modules.legislation.deadlines')(shared)

local lawState = shared.lawState
local outcome = shared.outcome
local decide = shared.decide
local hasText = shared.hasText
local chargeStatements = shared.chargeStatements
local closeOverdue = shared.closeOverdue
-- For modules/legislation/test.lua.
return { outcome = outcome, cleanCharges = cleanCharges, chargeStatements = chargeStatements, lawState = lawState, decide = decide, closeOverdue = closeOverdue, hasText = hasText }
