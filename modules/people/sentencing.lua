-- Domain-only system transitions: never manufacture a privileged MDT actor.
return function(mdt, helpers)
    local v = mdt.validate
    local system = mdt.system()
    local serial = require 'server.core.serial'
    local tableName = 'blue_mdt_people_sentences'
    local function get(id)
        return MySQL.single.await('SELECT * FROM ' .. tableName .. ' WHERE id=?', { id })
    end
    local function record(id) return { type = 'sentence', id = id } end
    local function result(row)
        return { id = row.id, kind = 'sentence', fine = row.fine, jail_months = row.jail_months,
            fine_status = row.fine_status, jail_status = row.jail_status, destination_status = row.destination_status }
    end
    local function transition(a, row, field, from, to, permission)
        assert(field == 'fine_status' or field == 'jail_status' or field == 'destination_status')
        local statements = {
            { query = 'UPDATE ' .. tableName .. ' SET ' .. field .. '=? WHERE id=? AND ' .. field .. '=?', values = { to, row.id, from } },
        }
        local options = { reason = 'People: ' .. field .. ' ' .. from .. ' -> ' .. to,
            check = function()
                local live = get(row.id)
                if permission and not mdt.can(a, permission, record(row.id)) then return false, 'no_permission' end
                return live and live[field] == from, 'bad_transition'
            end }
        local ok
        if permission == 'sentences.edit' then
            options.action = 'edit'
            ok = mdt.records.update(a, 'sentence', row.id, statements, options)
        else ok = system.update('sentence', row.id, statements, options) end
        if not ok then return false end
        row[field] = to
        mdt.audit.log(a, { action = 'people.systemTransition', record = record(row.id), details = { field = field, from = from, to = to } })
        mdt.broadcastRecord('sentence', row.id, 'people.changed', { id = row.id })
        mdt.revisions.save(a, 'sentence', row.id, result(row), { summary = 'System: ' .. field .. ' ' .. to })
        return true
    end
    local function online(cid)
        if GetResourceState('qbx_core') ~= 'started' then return end
        local ok, player = pcall(function() return exports.qbx_core:GetPlayerByCitizenId(cid) end)
        if ok and player and player.PlayerData.citizenid == cid then return player end
    end
    -- Older city collections used a blank destination. Only a recorded deposit
    -- attempt distinguishes those receipts from genuine no-account sentences.
    local function cityDeposit(row)
        return row.destination == helpers.cityDestination or row.destination == '' and row.destination_status ~= 'none'
    end
    local function deposit(a, row, claim)
        if row.fine_status ~= 'paid_bank' or row.fine < 1 then return end
        if row.destination_status ~= (claim and 'retry_claimed' or 'pending') then return end
        local city = cityDeposit(row)
        if city and GetResourceState('blue_city') ~= 'started' then return end
        if not transition(a, row, 'destination_status', row.destination_status, claim or 'depositing') then return end
        local ok, value = pcall(function()
            if city then
                return exports.blue_city:Collect('court', row.fine, {
                    job = 'judge', reason = 'MDT fine ' .. row.id, citizenid = row.citizenid,
                })
            end
            if GetResourceState('blue_business') ~= 'started' then return false end
            return exports.blue_business:AddMoney(row.destination, row.fine, 'MDT fine ' .. row.id)
        end)
        transition(a, row, 'destination_status', claim or 'depositing', ok and value == true and 'deposited' or 'pending_review')
    end
    local function collect(a, row)
        if row.fine_status ~= 'outstanding' then return end
        local player = online(row.citizenid)
        if not player then return 'person_offline' end
        if (tonumber(player.PlayerData.money.bank) or 0) < row.fine then return 'insufficient_funds' end
        if not transition(a, row, 'fine_status', 'outstanding', 'charging') then return end
        player = online(row.citizenid)
        if not player or (tonumber(player.PlayerData.money.bank) or 0) < row.fine then
            transition(a, row, 'fine_status', 'charging', 'outstanding'); return player and 'insufficient_funds' or 'person_offline'
        end
        local ok, paid = pcall(function() return exports.qbx_core:RemoveMoney(row.citizenid, 'bank', row.fine, 'mdt-sentence-' .. row.id) end)
        if not ok then transition(a, row, 'fine_status', 'charging', 'pending_review'); return end
        if paid ~= true then transition(a, row, 'fine_status', 'charging', 'outstanding'); return 'payment_refused' end
        if transition(a, row, 'fine_status', 'charging', 'paid_bank') then deposit(a, row) end
    end
    -- The officer must stand with the person: jailing someone from across the map is not RP.
    local JAIL_RANGE <const> = 15.0
    local function nearby(a, src)
        local mine, theirs = GetPlayerPed(a.source), GetPlayerPed(src)
        if not mine or mine == 0 or not theirs or theirs == 0 then return false end
        if GetPlayerRoutingBucket(a.source) ~= GetPlayerRoutingBucket(src) then return false end
        return #(GetEntityCoords(mine) - GetEntityCoords(theirs)) <= JAIL_RANGE
    end
    -- The prison persists each minute and term. A client-writable player state bag cannot choose the
    -- remaining time.
    local function prisonTime(row)
        return v.int(MySQL.scalar.await(
            'SELECT COALESCE((SELECT jailtime FROM xt_prison WHERE identifier=?),0)', { row.citizenid }), 0, 99999)
    end
    local function served(row)
        local remaining = prisonTime(row)
        return remaining and v.int(row.jail_months, 1, 99999 - remaining) and remaining or nil
    end
    local function jail(a, row)
        if row.jail_status ~= 'manual_required' or GetResourceState('xt-prison') ~= 'started' then return end
        local player = online(row.citizenid)
        local src = player and player.PlayerData.source
        if not src or mdt.sourceOf(row.citizenid) ~= src then return end
        if not nearby(a, src) then return 'too_far' end
        -- Both callers hold the citizen FIFO. Keep the read, claim and the
        -- yielding SetJailTime in it.
        local remaining = served(row)
        if not remaining then return 'jail_limit' end
        if not transition(a, row, 'jail_status', 'manual_required', 'applying', 'sentences.jail') then return end
        if not mdt.can(a, 'sentences.jail', record(row.id)) or mdt.sourceOf(row.citizenid) ~= src
            or GetResourceState('xt-prison') ~= 'started' or not nearby(a, src) then
            transition(a, row, 'jail_status', 'applying', 'manual_required')
            return 'too_far'
        end
        -- The prison refuses when the time is no longer the one read here: released, escaped, /jail or a minute
        -- served in between. Then nothing was written, so read again and add to what is left now.
        local months, ok, accepted, moved
        for _ = 1, 3 do
            remaining = served(row)
            if not remaining then transition(a, row, 'jail_status', 'applying', 'manual_required'); return 'jail_limit' end
            months = remaining + row.jail_months
            ok, accepted = pcall(function() return exports['xt-prison']:SetJailTime(src, months, remaining) end)
            -- The provider can also return false after an internal error. A matching
            -- new total could be our own write. Do not add the term a second time.
            local after = ok and accepted == false and prisonTime(row)
            moved = after and after ~= remaining and after ~= months
            if not moved then break end
        end
        if not ok or accepted ~= true then
            -- An exception might follow a committed write. Do not offer a replay.
            if ok and accepted == false then
                transition(a, row, 'jail_status', 'applying', moved and 'manual_required' or 'failed')
                if not moved then return 'jail_review' end
            end
            return
        end
        if remaining > 0 then
            transition(a, row, 'jail_status', 'applying', 'applied_xt')
            return
        end
        -- Only movement is asynchronous. Never confiscate or move a prisoner twice.
        CreateThread(function()
            local sent, moved = pcall(function()
                if mdt.sourceOf(row.citizenid) ~= src then return false end
                return lib.callback.await('xt-prison:client:enterJail', src, months)
            end)
            serial('people:citizen:' .. row.citizenid, function()
                transition(a, row, 'jail_status', 'applying', sent and moved and 'applied_xt' or 'time_set')
            end)
        end)
    end
    local booking = require 'modules.people.booking'
    local calculate = require('modules.people.negotiations')(mdt, helpers.mayCreate)
    local function sentence(a, data, link)
        local key = v.id(data.request)
        if not key then return nil, 'bad_request' end
        return serial('people:request:' .. a.citizenid .. ':' .. key, function()
            local prior = MySQL.single.await('SELECT * FROM ' .. tableName .. ' WHERE request_actor=? AND request_key=?', { a.citizenid, key })
            if prior then
                if not mdt.can(a, 'sentences.view', record(prior.id)) then return nil, 'no_permission' end
                if prior.citizenid ~= data.id or (prior.report_id or '') ~= (link and link.report or '') then return nil, 'bad_request' end
                if not mdt.can(a, 'people.view', { type = 'person', id = prior.citizenid }) then return nil, 'no_permission' end
                return result(prior)
            end
            local subject, err = helpers.person(a, data.id)
            if not subject then return nil, err end
            local title, reduction = v.text(data.title, 160), v.int(data.reduction or 0, 0, 50)
            if not title or not reduction then return nil, 'bad_request' end
            local copies, chargeError = helpers.charges(data.charges, link)
            if not copies then return nil, chargeError end
            if not helpers.mayCreate(a, 'sentences.create') or reduction > 0 and not helpers.mayCreate(a, 'sentences.reduce') then return nil, 'no_permission' end
            local outcome, check = calculate(a, data, copies, link, reduction)
            if not outcome then return nil, check end
            local destination = MySQL.scalar.await("SELECT destination FROM blue_mdt_people_settings WHERE id='fines'") or ''
            local fine, months, points = outcome.fine, outcome.jail, outcome.licencePoints
            local row = { id = helpers.uuid(), citizenid = subject.citizenid, fine = fine, jail_months = months,
                title = title, charges = copies, outcome = outcome, points = points, reduction = reduction,
                fine_status = fine > 0 and 'outstanding' or 'none', jail_status = months > 0 and 'manual_required' or 'none',
                destination = destination, destination_status = destination ~= '' and fine > 0 and 'pending' or 'none' }
            local function guard(live)
                if not mdt.can(live, 'people.view', { type = 'person', id = row.citizenid }) then return false, 'no_permission' end
                return check(live)
            end
            if not mdt.can(a, 'people.view', { type = 'person', id = row.citizenid }) then return nil, 'no_permission' end
            local ok, why = booking.create(a, 'sentence', row.id, {
                { query = "INSERT INTO " .. tableName .. " (id,citizenid,title,charges,fine,jail_months,points,reduction,fine_status,jail_status,request_actor,request_key,destination,destination_status,report_id,outcome) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,NULLIF(?,''),?)",
                  values = { row.id,row.citizenid,title,json.encode(copies),fine,months,points,reduction,row.fine_status,row.jail_status,a.citizenid,key,destination,row.destination_status,link and link.report or '',json.encode(outcome) } },
            }, link, guard, nil, data.negotiation ~= nil)
            if not ok then return nil, why end
            helpers.changed(a, 'sentence', row.id, row)
            require('modules.announce.emit').emit('sentence.passed', record(row.id), { citizenid = row.citizenid })
            serial('people:citizen:' .. row.citizenid, function() collect(a, row); if mdt.can(a, 'sentences.jail', record(row.id), { silent = true }) then jail(a, row) end end)
            return result(assert(get(row.id)))
        end)
    end
    mdt.callback('people.sentence', { perm = 'sentences.create' }, function(a, data)
        return booking.run(a, data, 'sentence', function(link) return sentence(a, data, link) end)
    end)
    for name, fn in pairs({ collectFine = collect, applyJail = jail }) do
        local perm = name == 'applyJail' and 'sentences.jail' or 'sentences.collect'
        mdt.callback('people.' .. name, { perm = perm }, function(a, data)
            local id = v.id(data.id)
            if not id then return nil, 'bad_request' end
            if not mdt.can(a, perm, record(id)) then return nil, 'no_permission' end
            local row = get(id)
            if not row then return nil, 'not_found' end
            return serial('people:citizen:' .. row.citizenid, function()
                row = get(id)
                if not mdt.can(a, perm, record(id)) then return nil, 'no_permission' end
                local reason = fn(a, row)
                local reply = result(assert(get(id)))
                reply.reason = reason
                return reply
            end)
        end)
    end
    -- Explicit recovery only: never automatically repeat an interrupted jail application.
    mdt.callback('people.resetJail', { perm = 'sentences.jail' }, function(a, data)
        local id, reason = v.id(data.id), v.text(data.reason, 500)
        if not id or not reason then return nil, 'bad_request' end
        local row = get(id)
        if not row then return nil, 'not_found' end
        return serial('people:citizen:' .. row.citizenid, function()
            row = get(id)
            if not mdt.can(a, 'sentences.jail', record(id)) then return nil, 'no_permission' end
            local from = row.jail_status
            if data.expectedStatus and data.expectedStatus ~= from then return nil, 'bad_transition' end
            local choice = data.choice or 'mark_time_set'
            if from == 'failed' then
                if data.verified ~= true or not data.choice then return nil, 'custody_evidence_required' end
                if choice ~= 'allow_retry' and choice ~= 'mark_time_set' then return nil, 'bad_request' end
            elseif from ~= 'applying' or choice ~= 'mark_time_set' then
                return nil, 'bad_transition'
            end
            -- Enabling a retry does not itself call the provider. Apply jail still
            -- checks permissions, proximity and the live term under the citizen lock.
            local to = choice == 'allow_retry' and 'manual_required' or 'time_set'
            if not transition(a, row, 'jail_status', from, to, 'sentences.jail') then return nil, 'bad_transition' end
            mdt.audit.log(a, { action = 'people.jailReset', record = record(id), details = {
                reason = reason, choice = choice, from = from, to = to, verified = data.verified == true,
            } })
            return result(row)
        end)
    end)
    mdt.callback('people.reviewFine', { perm = 'sentences.edit' }, function(a, data)
        local id, reason = v.id(data.id), v.text(data.reason, 500)
        local status = v.enum(data.status, { paid_bank = true, waived = true })
        if not id or not reason or not status then return nil, 'bad_request' end
        if not mdt.can(a, 'sentences.edit', record(id)) then return nil, 'no_permission' end
        local row = get(id)
        if not row then return nil, 'not_found' end
        return serial('people:citizen:' .. row.citizenid, function()
            row = get(id)
            if row.fine_status ~= 'charging' and row.fine_status ~= 'pending_review' then return nil, 'bad_transition' end
            if not mdt.can(a, 'sentences.edit', record(id)) then return nil, 'no_permission' end
            -- Marking paid pays the business account, and a stuck charge may or may not have taken the money:
            -- both need someone who can check the bank (people.manage), not only sentences.edit.
            if (status == 'paid_bank' or row.fine_status == 'charging') and not mdt.can(a, 'people.manage', record(id)) then
                return nil, 'no_permission'
            end
            if not transition(a, row, 'fine_status', row.fine_status, status, 'sentences.edit') then return nil, 'bad_transition' end
            mdt.audit.log(a, { action = 'people.fineReviewed', record = record(id), details = { status = status, reason = reason } })
            if status == 'paid_bank' then deposit(a, row)
            elseif status == 'waived' and row.destination_status == 'pending' then transition(a, row, 'destination_status', 'pending', 'cancelled') end
            return result(assert(get(id)))
        end)
    end)
    mdt.callback('people.unsettledDeposits', { perm = 'people.manage', read = true }, function(a, data)
        local page = v.page(data, 20)
        local where, params = mdt.sqlFilter(a, 'people.manage', 'sentence', 'r')
        local base = " FROM " .. tableName .. " d JOIN blue_mdt_records r ON r.record_type='sentence' AND r.record_id=d.id WHERE d.fine_status='paid_bank' AND d.destination_status IN ('pending','depositing','pending_review','retry_claimed','retry_depositing') AND " .. where
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        params[#params+1], params[#params+2] = page.perPage, page.offset
        local list = MySQL.query.await('SELECT d.id,d.destination,d.destination_status,d.fine,d.fine_status,d.deposit_retry' .. base .. ' ORDER BY d.created_at,d.id LIMIT ? OFFSET ?', params) or {}
        return v.pageResult(mdt.filter(a, 'people.manage', 'sentence', list), total, page)
    end)
    mdt.callback('people.resolveDeposit', { perm = 'people.manage' }, function(a, data)
        local id, reason = v.id(data.id), v.text(data.reason, 500)
        local action = v.enum(data.action, { deposited = true, retry = true, cancelled = true })
        if not id or not reason or not action then return nil, 'bad_request' end
        if not mdt.can(a, 'people.manage', record(id)) then return nil, 'no_permission' end
        local row = get(id)
        if not row then return nil, 'not_found' end
        return serial('people:citizen:' .. row.citizenid, function()
            row = get(id)
            if not mdt.can(a, 'people.manage', record(id)) then return nil, 'no_permission' end
            if not ({pending=true,depositing=true,pending_review=true,retry_claimed=true,retry_depositing=true})[row.destination_status] then return nil, 'bad_transition' end
            if row.fine_status ~= 'paid_bank' then return nil, 'payment_unconfirmed' end
            if action == 'deposited' and (row.destination_status == 'pending' or row.destination_status == 'retry_claimed') then return nil, 'bad_transition' end
            local balance
            if action ~= 'cancelled' and cityDeposit(row) then
                -- Court collections can be split across accounts. Reconcile the
                -- exact city ledger reference instead of a business balance.
                if data.verified ~= true or data.reference ~= 'MDT fine ' .. id then return nil, 'city_evidence_required' end
                if action == 'retry' and GetResourceState('blue_city') ~= 'started' then return nil, 'city_unavailable' end
            elseif action ~= 'cancelled' then
                local ok, value = pcall(function()
                    if GetResourceState('blue_business') ~= 'started' or GetResourceState('Renewed-Banking') ~= 'started' then return nil end
                    return exports.blue_business:GetBalance(row.destination) end)
                if not ok or type(value) ~= 'number' then return nil, 'business_unavailable' end
                balance = value
                if data.balance ~= balance then return nil, 'balance_changed' end
                if data.verified ~= true then return nil, 'evidence_required' end
            end
            if action == 'retry' and row.destination_status ~= 'retry_claimed' and (tonumber(row.deposit_retry) or 0) ~= 0 then return nil, 'retry_used' end
            local priorDestination = row.destination_status
            if action == 'retry' and row.destination_status == 'retry_claimed' then
                deposit(a, row, 'retry_depositing')
            elseif action == 'retry' then
                local from = row.destination_status
                local ok = system.update('sentence', id, {{query = 'UPDATE ' .. tableName .. ' SET destination_status=?,deposit_retry=1 WHERE id=? AND destination_status=? AND deposit_retry=0', values = {'retry_claimed',id,from}}}, {
                    reason = 'People: claim single deposit retry', check = function() local live=get(id);return live and live.destination_status==from and (tonumber(live.deposit_retry) or 0)==0 and mdt.can(a, 'people.manage', record(id)) end })
                if not ok then return nil, 'bad_transition' end
                row.destination_status = 'retry_claimed'
                deposit(a, row, 'retry_depositing')
            else
                if not transition(a, row, 'destination_status', row.destination_status, action, 'people.manage') then return nil, 'bad_transition' end
            end
            mdt.audit.log(a, { action = 'people.depositResolved', record = record(id), details = {
                action = action, reason = reason, balance = balance, from = priorDestination,
                reference = cityDeposit(row) and 'MDT fine ' .. id or nil,
            } })
            return result(assert(get(id)))
        end)
    end)
    mdt.callback('people.depositBalance', { perm = 'people.manage', read = true }, function(a, data)
        local id = v.id(data.id)
        if not id then return nil, 'bad_request' end
        if not mdt.can(a, 'people.manage', record(id)) then return nil, 'no_permission' end
        local row=get(id)
        if not row then return nil, 'not_found' end
        if cityDeposit(row) then return { reference = 'MDT fine ' .. id } end
        if row.destination == '' then return nil, 'bad_transition' end
        local ok, value=pcall(function()
            if GetResourceState('blue_business') ~= 'started' or GetResourceState('Renewed-Banking') ~= 'started' then return nil end
            return exports.blue_business:GetBalance(row.destination) end)
        if not ok or type(value)~='number' then return nil,'business_unavailable' end
        return {balance=value}
    end)
    -- Server-local hook, never RegisterNetEvent: verify stable citizen/source values across msgpack copies.
    AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
        if not mdt.ready or not player or not player.PlayerData then return end
        local cid = player.PlayerData.citizenid
        local live = online(cid)
        if not live or live.PlayerData.source ~= player.PlayerData.source then return end
        serial('people:citizen:' .. cid, function()
            for _, row in ipairs(MySQL.query.await("SELECT * FROM " .. tableName .. " WHERE citizenid=? AND fine_status='outstanding' ORDER BY created_at,id", { cid }) or {}) do collect(nil, row) end
        end)
    end)
end
