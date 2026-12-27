-- Made with AI. Orders never rewrite a sentence, its access controls or its financial history.
local mdt = require 'server.mdt'
local serial = require 'server.core.serial'
local policy = require 'server.core.policy'
local v = mdt.validate
local orders = {}
local quiet <const> = { silent = true, nowatch = true }

-- Even a direct link, revision, reference or duplicate booking must resolve a live sentence.
-- The foundation merges the original visibility, ACL and tags into these defaults.
function orders.envelopes(ids)
    local out = {}
    for _, row in ipairs(MySQL.query.await([[SELECT s.id,r.department_id,r.author
        FROM blue_mdt_people_sentences s JOIN blue_mdt_records r ON r.record_type='sentence' AND r.record_id=s.id
        WHERE s.id IN (?) AND s.expunged_at IS NULL]], { ids }) or {}) do
        out[row.id] = { department = row.department_id, author = row.author }
    end
    return out
end

local function holds(a, perm)
    for _, id in ipairs(mdt.granting(a, perm)) do if id == a.primary then return true end end
    return false
end

-- A police administrator, secondary membership or off-duty job cannot act as a court.
local function judicial(a, action)
    if a.superadmin then return mdt.current(a) end
    local m = a.memberships and a.memberships[a.primary]
    if not m or not m.active or not m.viaJob or a.onduty ~= true then return false end
    local dept = mdt.directory.get(a.primary)
    if not dept or dept.type ~= 'doj' or not holds(a, 'people.view') or not holds(a, 'sentences.view')
        or not holds(a, 'sentences.' .. action) then return false end
    if action ~= 'expunge' and (not m.admin or not holds(a, 'sentences.expunged')) then return false end
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local data = player and player.PlayerData
    local job = data and data.job
    return job and data.citizenid == a.citizenid and job.onduty == true and job.name == a.job
        and job.grade and job.grade.level == a.grade and dept.jobs[a.job] and a.grade >= dept.jobs[a.job]
        and mdt.current(a) or false
end

local function subject(a, cid)
    return cid and cid:lower() ~= a.citizenid:lower() and mdt.can(a, 'people.view', { type = 'person', id = cid }, quiet)
end

function orders.canReview(a, cid)
    return judicial(a, 'expunged') and subject(a, cid) or false
end

function orders.canExpunge(a, row)
    return judicial(a, 'expunge') and subject(a, row.citizenid)
        and mdt.can(a, 'sentences.view', { type = 'sentence', id = row.id }, quiet) or false
end

-- Only terminal states qualify. The prison persists remaining time independently of client state bags.
function orders.settled(row)
    if not (row.fine == 0 and row.fine_status == 'none'
        or row.fine > 0 and (row.fine_status == 'paid_bank' or row.fine_status == 'waived'))
        or not (row.destination_status == 'none' or row.destination_status == 'deposited' or row.destination_status == 'cancelled') then
        return nil, 'sentence_unsettled'
    end
    if row.jail_months == 0 and row.jail_status == 'none' then return true end
    if row.jail_months <= 0 or (row.jail_status ~= 'applied_xt' and row.jail_status ~= 'time_set') then return nil, 'sentence_unsettled' end
    if GetResourceState('xt-prison') ~= 'started' then return nil, 'custody_unverified' end
    local ok, time = pcall(MySQL.scalar.await, 'SELECT jailtime FROM xt_prison WHERE identifier=?', { row.citizenid })
    if not ok or not v.int(time, 0) or GetResourceState('xt-prison') ~= 'started' then return nil, 'custody_unverified' end
    if tonumber(time) ~= 0 then return nil, 'sentence_unsettled' end
    return true
end

-- The ordinary envelope is intentionally absent while hidden. The judicial register and restore
-- use the original record's visibility, sharing, seals, restricted tags and denies in SQL.
local function scope(a, predicate, args)
    local where, params = mdt.sqlFilter(a, 'sentences.view', 'sentence', 'r')
    for _, param in ipairs(params) do args[#args + 1] = param end
    return [[ FROM blue_mdt_people_sentences s JOIN blue_mdt_records r
        ON r.record_type='sentence' AND r.record_id=s.id ]] .. predicate .. ' AND (' .. where .. ')', args
end

mdt.callback('people.expungements', { perm = 'sentences.expunged', read = true }, function(a, data)
    local cid = v.citizenid(data.id)
    if not cid then return nil, 'bad_request' end
    if not orders.canReview(a, cid) then return nil, 'no_permission' end
    local page = v.page(data, 5)
    local base, params = scope(a, 'JOIN blue_mdt_people_expungements e ON e.sentence_id=s.id WHERE s.citizenid=?', { cid })
    local count = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
    params[#params + 1], params[#params + 2] = page.perPage, page.offset
    local rows = MySQL.query.await([[SELECT e.id,s.id AS sentence,s.title,e.version,e.decision AS action,e.reason,
        e.actor_name AS author,UNIX_TIMESTAMP(e.created_at) AS at,
        (s.expunged_at IS NOT NULL AND e.version=s.expunge_version) AS latest]]
        .. base .. ' ORDER BY e.id DESC LIMIT ? OFFSET ?', params) or {}
    local restore = judicial(a, 'restore')
    if not orders.canReview(a, cid) then return nil, 'no_permission' end
    for _, row in ipairs(rows) do
        row.canRestore = restore and row.action == 'expunge' and v.bool(row.latest)
        row.latest = nil
    end
    mdt.audit.log(a, { action = 'people.expungements', permission = 'sentences.expunged' })
    return v.pageResult(rows, count, page)
end)

local function decide(a, data, action)
    local id, version, reason = v.id(data.id), v.int(data.version, 0, 4294967294), v.text(data.reason, 501)
    if not id or not version or not reason or utf8.len(reason) > 500 then return nil, 'bad_request' end
    if not judicial(a, action) then return nil, 'no_permission' end
    local expunge = action == 'expunge'
    if expunge and not mdt.can(a, 'sentences.view', { type = 'sentence', id = id }, quiet) then return nil, 'no_permission' end
    local function read()
        local base, params = scope(a, 'WHERE s.id=?', { id })
        return MySQL.single.await([[SELECT s.id,s.citizenid,s.fine,s.fine_status,s.destination_status,s.jail_months,s.jail_status,
            s.expunge_version,(s.expunged_at IS NOT NULL) AS hidden]] .. base, params)
    end
    local first = read()
    if not first or first.id ~= id or not subject(a, first.citizenid) then return nil, 'no_permission' end
    local cid = first.citizenid
    -- Take the same locks in the same order as collection and jail transitions.
    return serial('people:citizen:' .. cid, function()
        return mdt.records.lockMany({ { 'person', cid }, { 'sentence', id } }, function()
            local stamp = policy.epoch
            local row = read()
            if not row or row.citizenid ~= cid or not subject(a, cid) or not judicial(a, action) then return nil, 'no_permission' end
            if row.expunge_version ~= version or v.bool(row.hidden) ~= (not expunge) then return nil, 'stale' end
            if expunge then
                if not orders.canExpunge(a, row) then return nil, 'no_permission' end
                local ok, why = orders.settled(row)
                if not ok then return nil, why end
            end
            if not judicial(a, action) or stamp ~= policy.epoch then return nil, 'stale' end
            -- A changed row yields NULL for the required sentence_id, aborting the transaction.
            -- The lock lasts through the update and the unique version rejects duplicate decisions.
            local ok, committed = pcall(MySQL.transaction.await, {
                { query = [[INSERT INTO blue_mdt_people_expungements (version,decision,actor,actor_name,reason,sentence_id)
                    VALUES (?,?,?,?,?,(SELECT id FROM blue_mdt_people_sentences WHERE id=? AND citizenid=?
                    AND expunge_version=? AND (expunged_at IS NOT NULL)=? AND fine=? AND fine_status=?
                    AND destination_status=? AND jail_months=? AND jail_status=? FOR UPDATE))]],
                    values = { version + 1, action, a.citizenid, v.text(a.name, 160) or a.citizenid, reason,
                        id, cid, version, expunge and 0 or 1, row.fine, row.fine_status, row.destination_status, row.jail_months, row.jail_status } },
                { query = [[UPDATE blue_mdt_people_sentences SET expunged_at=IF(?='expunge',NOW(),NULL),
                    expunge_version=expunge_version+1 WHERE id=? AND expunge_version=?]], values = { action, id, version } },
            })
            if not ok or not committed then return nil, 'transaction_failed' end
            -- Invalidate cached envelopes, watched links and in-flight reads before the next yield.
            policy.changed({ type = 'sentence', id = id })
            mdt.audit.log(a, { action = 'people.' .. action, permission = 'sentences.' .. action })
            mdt.broadcastRecord('person', cid, 'people.changed', { id = cid })
            return true
        end)
    end)
end

mdt.callback('people.expunge', { perm = 'sentences.expunge' }, function(a, data) return decide(a, data, 'expunge') end)
mdt.callback('people.restore', { perm = 'sentences.restore' }, function(a, data) return decide(a, data, 'restore') end)
return orders
