-- Callbacks the NUI calls, and pushes the server sends to open MDTs.
--
--   mdt.callback('roster.list', { perm = 'roster.view' }, function(actor, data)
--       return rows                 -- the NUI gets { ok = true, data = rows }
--       -- or: return nil, 'not_found'  -> { ok = false, error = 'not_found' }
--   end)
--
-- Every callback: the player must be an active department member (or super-admin), hold `permission`
-- (any of a list), stay under the rate limit and send at most `maxBytes` of JSON. Errors are caught.
local serverConfig = require 'config.server'
local actor = require 'server.core.actor'
local access = require 'server.core.access'

local api = {}

local limits = serverConfig.limits

---@class MdtCallbackOptions
---@field perm string? registered permission
---@field custom boolean? handler checks its own record/session policy
---@field reason string? mandatory explanation for public/custom policy
---@field cost number? token-bucket cost
---@field offDuty boolean? also allow members who are off duty
---@field public boolean? anyone with a character may call it (the civilian portal); handler gets (src, data)
---@field maxBytes integer? largest payload, default limits.payloadBytes
---@field read boolean? the handler only reads: if any record policy changes while it builds the reply, the whole
---reply is rebuilt once, then refused as 'stale'. Never set it on a handler that writes.

---@type table<string, true>
local names = {}
local registered = {}
local inventory = {}
---@type table<string, true>
local publicNames = {}
local currentModule
local staged, stagedNames

function api.setModule(name)
    currentModule = name
    if name then staged, stagedNames = {}, {} end
end

function api.finishModule(ok)
    local pending = staged
    staged, stagedNames = nil, nil
    if ok then for _, item in ipairs(pending or {}) do api.register(table.unpack(item)) end end
end

-- Token buckets, per player.
local buckets = {}

---@param src integer
---@param cost number?
---@return boolean
local function take(src, cost)
    local now = GetGameTimer() / 1000
    local bucket = buckets[src]

    if not bucket then
        bucket = { tokens = limits.burst, at = now }
        buckets[src] = bucket
    end

    bucket.tokens = math.min(limits.burst, bucket.tokens + (now - bucket.at) * limits.perSecond)
    bucket.at = now

    if bucket.tokens < (cost or 1) then return false end

    bucket.tokens = bucket.tokens - (cost or 1)

    return true
end

AddEventHandler('playerDropped', function() buckets[source] = nil end)

---@param data any
---@param max integer
---@return boolean
local function fits(data, max)
    if data == nil then return true end
    if type(data) ~= 'table' then return type(data) ~= 'string' or #data <= max end

    local ok, encoded = pcall(json.encode, data)

    return ok and #encoded <= max
end

---@param a MdtActor?
---@param options MdtCallbackOptions
---@return boolean ok
---@return string? error
function api.gate(a, options)
    if not a then return false, 'no_access' end

    if not a.superadmin then
        if not a.member then return false, 'no_access' end
        if #a.departments == 0 and not options.offDuty then return false, 'off_duty' end
    end

    local perm = options.perm

    if type(perm) == 'string' then
        if not access.can(a, perm) then return false, 'no_permission' end
    elseif type(perm) == 'table' then
        local any = false

        for i = 1, #perm do
            if access.can(a, perm[i]) then
                any = true
                break
            end
        end

        if not any then return false, 'no_permission' end
    end

    return true
end

---@param name string
---@param fn function
---@param ... any
---@return table
local function run(name, fn, ...)
    local ok, result, err = pcall(fn, ...)

    if not ok then
        lib.print.error(('callback %s failed: %s'):format(name, result))
        return { ok = false, error = 'server_error' }
    end

    if err then return { ok = false, error = err } end

    return { ok = true, data = result }
end

-- A read handler's checks each pass when made, but a later await in the same reply can span a seal or ACL
-- change: stamp the policy epoch before building it and rebuild (once) if it moved before returning.
local function respond(name, handler, options, ...)
    if not options.read then return run(name, handler, ...) end
    local policy = require 'server.core.policy'
    for _ = 1, 2 do
        local stamp = policy.epoch
        local result = run(name, handler, ...)
        if policy.epoch == stamp then return result end
    end
    return { ok = false, error = 'stale' }
end

-- Always let staff close the tablet, acknowledge notices and finish an
-- already-authorised document save. New work waits for acknowledgement.
local noticeExempt = {
    ['mdt.session'] = true, ['mdt.close'] = true, ['layout.save'] = true, ['web.revoke'] = true,
    ['docs.leave'] = true, ['docs.update'] = true, ['docs.snapshot'] = true,
    ['bulletins.notices.pending'] = true, ['bulletins.notices.read'] = true,
    ['bulletins.notices.acknowledge'] = true,
}

local function noticeError(a, name, data)
    if not names['bulletins.notices.pending'] or noticeExempt[name]
        or (name == 'units.setStatus' and data.status == 'offduty') then return end
    local ok, blocked, err = pcall(function() return require('modules.bulletins.notices').blocked(a) end)
    if not ok then return 'notice_unavailable' end
    if blocked == nil then return err or 'notice_unavailable' end
    if blocked then return 'notice_required' end
end

---Registers an NUI callback. Inside a module, the name must start with '<module>.'.
---@param name string
---@param options MdtCallbackOptions?
---@param handler fun(actor: MdtActor|integer, data: table): any, string?
function api.register(name, options, handler)
    options = options or {}

    assert(type(name) == 'string' and name:match('^[%w_]+%.[%w_%.]+$'), ('bad callback name %s'):format(name))
    assert(not currentModule or name:sub(1, #currentModule + 1) == currentModule .. '.',
        ('callback %s must start with "%s."'):format(name, currentModule))
    assert(not names[name] and not publicNames[name], ('callback %s registered twice'):format(name))

    local perm = options.perm
    assert((type(perm) == 'string' and require('server.core.permissions').exists(perm))
        or ((options.public == true or options.custom == true) and type(options.reason) == 'string' and #options.reason > 0),
        ('callback %s must declare a registered perm or public/custom with reason'):format(name))
    if staged then
        assert(not stagedNames[name], 'duplicate staged callback')
        stagedNames[name] = true
        staged[#staged + 1] = { name, options, handler }
        return
    end
    inventory[name] = { name = name, module = currentModule or "core", policy = options.public and "public" or options.custom and "custom" or "permission", permission = options.perm, reason = options.reason, read = options.read == true }
    local maxBytes = options.maxBytes or limits.payloadBytes

    if options.public then
        publicNames[name] = true
    else
        names[name] = true
    end

    local function invoke(src, data)
        if not take(src, options.cost) then return { ok = false, error = 'rate_limited' } end
        if not fits(data, maxBytes) then return { ok = false, error = 'too_large' } end
        if data ~= nil and type(data) ~= 'table' then return { ok = false, error = 'bad_request' } end

        data = data or {}

        if options.public then
            if not actor.get(src) then return { ok = false, error = 'no_access' } end
            local result = respond(name, handler, options, src, data)
            if not actor.get(src) then return { ok = false, error = 'no_access' } end
            return result
        end

        local a = actor.get(src)
        local ok, err = api.gate(a, options)
        if not ok then return { ok = false, error = err } end
        if name:match('^bulletins%.notices%.') and api.isOpen(src) ~= 'mdt' then return { ok = false, error = 'no_access' } end
        local blocked = noticeError(a, name, data)
        if blocked then return { ok = false, error = blocked } end
        if not actor.current(a) then return { ok = false, error = 'session_changed' } end

        local result = respond(name, handler, options, a, data)
        if not actor.current(a) then
            -- Qbox can refresh the submitting officer during a pay rollback. Return only
            -- the generic failure to that same character, never a result from the old session.
            if name == 'pd.pay' and result.error == 'pay_failed' then
                local live = actor.get(src)
                if live and live.citizenid == a.citizenid then return { ok = false, error = 'pay_failed' } end
            end
            return { ok = false, error = 'session_changed' }
        end
        return result
    end
    registered[name] = invoke
    lib.callback.register(('blue_mdt:%s'):format(name), invoke)
end

-- Internal dispatch deliberately enters the exact same validation, policy and notice gates.
function api.invoke(name, src, data)
    local fn = registered[name]
    if not fn then return { ok = false, error = 'bad_request' } end
    return fn(src, data)
end

---Callback names the NUI may call: the MDT's, and the public ones.
---@return string[] mdt
---@return string[] public
-- Review inventory contains committed callbacks only, returned as detached copies.
function api.inventory()
    local out = {}
    for _, entry in pairs(inventory) do
        local copy = {}; for k, v in pairs(entry) do copy[k] = v end
        out[#out + 1] = copy
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function api.names()
    local mdt, public = {}, {}

    for name in pairs(names) do mdt[#mdt + 1] = name end
    for name in pairs(publicNames) do public[#public + 1] = name end

    return mdt, public
end

-- Open MDTs: source -> 'mdt' | 'public'.
---@type table<integer, string>
local open, watched = {}, {}
function api.watchRecord(src, recordType, id)
    if not open[src] then return end
    local mine = watched[src]
    if not mine then mine = { count = 0, ids = {} }; watched[src] = mine end
    local key = recordType .. ':' .. id
    if not mine.ids[key] then
        if mine.count >= 4000 then mine.overflow = true; mine.ids = {}; mine.count = 0 end
        mine.ids[key] = true; mine.count = mine.count + 1
    end
end
function api.recordViewers(recordType, id)
    local out = {}
    for src, mine in pairs(watched) do
        if open[src] and mine.ids[recordType .. ':' .. id] then out[src] = true
        elseif open[src] and mine.overflow then out[src] = 'overflow' end -- may not see this record: never send its id
    end
    return out
end

---@param src integer
---@param mode 'mdt'|'public'|nil
function api.setOpen(src, mode)
    open[src] = mode
    if not mode then watched[src] = nil end
end

---@param src integer
---@return string?
function api.isOpen(src)
    return open[src]
end

---@return table<integer, string>
function api.openSessions()
    return open
end

---Sends a live update to one open MDT. The NUI gets it through onPush(event).
---@param src integer
---@param event string
---@param data any
function api.push(src, event, data)
    if not open[src] then return end
    if actor.isBrowser(src) then
        TriggerEvent('blue_mdt:web:event', src, json.encode({ action = 'push', data = { event = event, data = data } }))
    else
        TriggerClientEvent('blue_mdt:client:push', src, event, data)
    end
end

function api.releaseBrowser(src)
    if not actor.isBrowser(src) then return end
    open[src], watched[src], buckets[src] = nil, nil, nil
end

-- The browser receives the same document envelope as client/docs.lua produces.
local docFields = { docState = 'state', docAccess = 'canEdit', docClosed = 'reason', docReject = 'reason',
    docPresence = 'members', docAwareness = 'update', docUpdate = 'update' }
function api.document(event, src, room, value, meta, latent)
    if actor.isBrowser(src) then
        if open[src] ~= 'mdt' then return end
        local kind = event:match('^blue_mdt:client:(%w+)$')
        local field = docFields[kind]
        if not field then return end
        meta = meta or value
        TriggerEvent('blue_mdt:web:event', src, json.encode({ action = 'doc', data = {
            kind = kind, room = room, [field] = value, token = meta.token, policy = meta.policy,
        } }))
    elseif latent then
        TriggerLatentClientEvent(event, src, 200000, room, value, meta)
    else
        TriggerClientEvent(event, src, room, value, meta)
    end
end

---Sends a live update to every open MDT whose actor passes `filter` (all when nil).
---@param event string
---@param data any
---@param filter (fun(actor: MdtActor): boolean)?
function api.broadcast(event, data, filter)
    local targets = {}
    for src, mode in pairs(open) do if mode == 'mdt' then targets[#targets + 1] = src end end
    for _, src in ipairs(targets) do -- filters can await (a policy change): never iterate `open` across them
        local a = filter and actor.get(src)

        -- A filter can await: send only if the session it judged is still this actor (R4-1).
        if open[src] == 'mdt' and (not filter or (a and filter(a) and open[src] == 'mdt' and actor.current(a))) then api.push(src, event, data) end
    end
end

---Any event that names a record: sends only to open MDTs whose current actor may view that record now
---(deny-wins, seal, ACL, sharing), without registering a watch. Nothing is sent once the record is gone:
---for a deletion, capture `api.readers` first and send with `api.pushActors` afterwards.
---@param recordType string
---@param id string
---@param event string
---@param data any
function api.broadcastRecord(recordType, id, event, data)
    for _, a in ipairs(api.readers(recordType, id)) do
        if open[a.source] == 'mdt' and actor.current(a) then api.push(a.source, event, data) end
    end
end
---The actors of open MDTs that may view the record now. Keep them to notify after a delete.
---@return MdtActor[]
function api.readers(recordType, id)
    local records, access = require 'server.core.records', require 'server.core.access'
    local def = records.type(recordType)
    local env = def and records.envelope(recordType, tostring(id))
    if not env then return {} end
    local candidates, out = {}, {}
    for src, mode in pairs(open) do
        local a = mode == 'mdt' and actor.get(src)
        if a then candidates[#candidates + 1] = a end
    end
    for _, a in ipairs(candidates) do -- access.can may await: never iterate `open` across it
        if access.can(a, def.permission .. '.view', env, { silent = true, nowatch = true }) then out[#out + 1] = a end
    end
    return out
end
---Pushes to captured actors whose session is still that character and generation (a replaced character
---or a re-login gets nothing).
---@param actors MdtActor[]
function api.pushActors(actors, event, data)
    for _, a in ipairs(actors) do
        if open[a.source] == 'mdt' and actor.current(a) then api.push(a.source, event, data) end
    end
end

AddEventHandler('playerDropped', function() open[source] = nil; watched[source] = nil end)
AddEventHandler('blue_mdt:logout', function(src)
    open[src] = nil
    watched[src] = nil
    TriggerClientEvent('blue_mdt:client:logout', src)
end)

return api
