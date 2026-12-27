-- Announcements: MDT events other server scripts may hear, chosen per department, plus hearing texts to
-- defendants through qbx_phone. Events carry ids, never titles. Sealed records announce nothing; restricted
-- records announce their id and visibility only. Listeners: AddEventHandler('blue_mdt:announce', fn(event, payload)).
local mdt = require 'server.mdt'
local v = mdt.validate
local bus = require 'modules.announce.emit'

mdt.permission('announce.manage', 'Manage announcements',
    "Choose which of your department's MDT events other scripts hear, and whether defendants get hearing texts.", { category = 'Management' })

-- fields: what an internal or public record's event may carry. Restricted records carry none of them.
local LIST <const> = {
    { key = 'warrant.issued', label = 'Warrant issued', fields = { 'citizenid' } },
    { key = 'warrant.resolved', label = 'Warrant served, closed or expired', fields = { 'citizenid', 'status' } },
    { key = 'bolo.created', label = 'BOLO created', fields = { 'plate', 'vin' } },
    { key = 'bolo.closed', label = 'BOLO closed', fields = { 'plate', 'vin' } },
    { key = 'sentence.passed', label = 'Sentence passed', fields = { 'citizenid' } },
    { key = 'hearing.scheduled', label = 'Hearing scheduled', fields = { 'startsAt', 'courtroom', 'status' } },
    { key = 'court.filed', label = 'Court document filed', fields = { 'kind', 'caseNo' } },
    { key = 'law.enacted', label = 'Law enacted', fields = { 'version', 'effectiveAt' } },
    { key = 'hearing.text', label = 'Text defendants about their new hearings (phone)', fields = {} },
}
local EVENTS = {}
for _, e in ipairs(LIST) do EVENTS[e.key] = e end
local SENDER <const> = 'LS Courts'

local function enabled(dept)
    local set = {}
    for _, key in ipairs(v.json(MySQL.scalar.await('SELECT events FROM blue_mdt_announce_settings WHERE department=?', { dept }), {})) do
        if EVENTS[key] then set[key] = true end
    end
    return set
end

-- The record's envelope, and the department whose settings decide (a law follows the bill that enacted it).
-- A stale or missing read announces nothing.
local function owner(record)
    local env, stale = mdt.records.envelope(record.type, record.id)
    if stale or not env then return end
    if not record.owner then return env, env.department end
    local by, byStale = mdt.records.envelope(record.owner.type, record.owner.id)
    if byStale or not by then return end
    return env, by.department
end

-- No viewer receives an announcement, so content goes out only for records anyone in the department may read:
-- not restricted, not sealed, and no tag ACL (review C-1 P1-2). A guarded record announces its id only.
local function open(env) return not mdt.access.guarded(env) end
-- A linked citizen is checked on their own profile: a visible warrant does not make a sealed person visible (P1-3).
local function personOpen(cid)
    if type(cid) ~= 'string' then return false end
    local env, stale = mdt.records.envelope('person', cid)
    if stale then return false end
    return env == nil or open(env)
end

local function phoneOf(cid)
    if GetResourceState('qbx_phone') ~= 'started' then return end
    local src = mdt.sourceOf(cid)
    if src then
        local ok, number = pcall(function() return exports.qbx_phone:GetPhoneNumber(src) end)
        if ok and number then return number end
    end
    local ok, number = pcall(MySQL.scalar.await, 'SELECT number FROM qbx_phone_simcards WHERE citizenid=? ORDER BY last_used IS NULL, last_used DESC LIMIT 1', { cid })
    return ok and number or nil
end

local function send(event, record, fields)
    local def = EVENTS[event]
    if not def or def.key == 'hearing.text' then return end
    local env, dept = owner(record)
    if not env or env.visibility == 'sealed' or not dept then return end
    local on = enabled(dept)
    local numbers = {}
    if event == 'hearing.scheduled' and on['hearing.text'] and fields.status == 'scheduled' and (tonumber(fields.startsAt) or 0) > os.time() then
        for _, cid in ipairs(fields.defendants or {}) do numbers[#numbers + 1] = phoneOf(cid) end
    end
    if not on[event] and #numbers == 0 then return end

    -- Read last, right before anything leaves: a record sealed or restricted meanwhile follows its new visibility.
    local fresh = owner(record)
    if not fresh or fresh.visibility == 'sealed' then return end
    if on[event] then
        local payload = { event = event, type = record.type, id = record.id, department = dept, visibility = fresh.visibility, at = os.time() }
        if open(fresh) then
            for _, key in ipairs(def.fields) do
                -- A function field is resolved now, at delivery (e.g. a VIN that may have been scratched meanwhile).
                local value = fields[key]
                if type(value) == 'function' then value = value() end
                if key ~= 'citizenid' or personOpen(value) then payload[key] = value end
            end
        end
        TriggerEvent('blue_mdt:announce', event, payload)
    end
    if #numbers > 0 then
        local detailed = ('You have a court hearing on %s%s.'):format(os.date('!%Y-%m-%d %H:%M UTC', fields.startsAt),
            (fields.courtroom and fields.courtroom ~= '') and (' in ' .. fields.courtroom) or '')
        -- Under the record lock (seal, ACL and tag attach take it) and the management lock (the only writer of a
        -- tag's own ACL), re-read before every text: no policy change lands while a text is delivered (C-1/C-2 P1-1).
        -- Management takes no record lock while holding its own, and lockMany sorts keys: no deadlock.
        mdt.records.lockMany({ { record.type, record.id }, { 'management_scope', 'all' } }, function()
            for _, number in ipairs(numbers) do
                local now = owner(record)
                if not now or now.visibility == 'sealed' or GetResourceState('qbx_phone') ~= 'started' then return end
                local body = open(now) and detailed or 'You have a court date. Contact LS Courts for the time and place.'
                pcall(function() exports.qbx_phone:SendMessage(SENDER, number, body) end)
            end
        end)
    end
end

local function manageable(a)
    if a.superadmin then
        if a.source and not mdt.current(a) then return {} end -- granting() does this check for everyone else
        local ids = {}
        for id in pairs(mdt.directory.all()) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
    end
    return mdt.granting(a, 'announce.manage')
end
local function manages(a, dept)
    for _, id in ipairs(manageable(a)) do if id == dept then return true end end
    return false
end

mdt.callback('announce.settings', { perm = 'announce.manage', read = true }, function(a, data)
    local ids = manageable(a)
    local dept = data.department == nil and ids[1] or v.int(data.department, 1)
    local events = {}
    for i, e in ipairs(LIST) do events[i] = { key = e.key, label = e.label } end
    if dept == nil then return { departments = ids, events = events, enabled = {} } end
    if not manages(a, dept) then return nil, 'no_permission' end
    local on, keys = enabled(dept), {}
    for _, e in ipairs(LIST) do if on[e.key] then keys[#keys + 1] = e.key end end
    if not manages(a, dept) then return nil, 'no_permission' end
    return { departments = ids, department = dept, events = events, enabled = keys }
end)

mdt.callback('announce.save', { perm = 'announce.manage' }, function(a, data)
    local dept = v.int(data.department, 1)
    if not dept or type(data.enabled) ~= 'table' then return nil, 'bad_request' end
    local keys = v.list(data.enabled, #LIST, function(key) return v.enum(key, EVENTS) end)
    if #keys ~= #data.enabled then return nil, 'bad_request' end
    if not manages(a, dept) then return nil, 'no_permission' end
    MySQL.update.await('INSERT INTO blue_mdt_announce_settings (department,events) VALUES (?,?) ON DUPLICATE KEY UPDATE events=VALUES(events), updated_at=CURRENT_TIMESTAMP', { dept, json.encode(keys) })
    mdt.audit.log(a, { action = 'announce.settings', details = { department = dept, events = keys } })
    return true
end)

-- legislation fires this after an enactment. Server-only event: the law is re-read, nothing is trusted but ids.
AddEventHandler('blue_mdt:lawEnacted', function(data)
    if type(data) ~= 'table' then return end
    local law, bill = v.id(data.law), v.id(data.bill)
    if not law or not bill then return end
    bus.emit('law.enacted', { type = 'law', id = law, owner = { type = 'bill', id = bill } }, { version = v.int(data.version, 1), effectiveAt = v.int(data.effectiveAt, 0) })
end)

bus.attach(function(event, record, fields)
    CreateThread(function()
        local ok, err = pcall(send, event, record, fields)
        if not ok then print(('^1[blue_mdt] announce %s failed: %s^0'):format(event, err)) end
    end)
end)

return { send = send, EVENTS = EVENTS }
