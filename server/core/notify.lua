-- MDT notifications (the bell): mentions, reminders, approvals. Pushed live to an open MDT, shown with
-- ox_lib notify when it is closed, and kept until read.
local actor = require 'server.core.actor'
local api = require 'server.core.api'
local validate = require 'server.core.validate'

local notify = {}
local counts, versions, epoch, versionCount = {}, {}, 0, 0
local policy = require 'server.core.policy'
-- Reads in flight compare the epoch first, so versions are reclaimed whenever it advances.
local function reset() counts, versions, epoch, versionCount = {}, {}, epoch + 1, 0 end
local function invalidate(cid)
    if not versions[cid] then
        versionCount = versionCount + 1
        if versionCount > 10000 then return reset() end
    end
    counts[cid] = nil; versions[cid] = (versions[cid] or 0) + 1
end
actor.onInvalidate(function(src)
    if not src then reset(); return end
    local p = exports.qbx_core:GetPlayer(src)
    if p then invalidate(p.PlayerData.citizenid) end
end)
policy.onChange(function(scope)
    if not scope then counts = {}; return end
    for cid, hit in pairs(counts) do
        if hit.records[scope.type .. ':' .. tostring(scope.id)] then invalidate(cid) end
    end
end)

---@class MdtNotification
---@field kind string 'mention' | 'reminder' | 'approval' | ...
---@field title string
---@field body string?
---@field link { page: string, params: table }? opens in a tab when clicked

local function visible(a, protected)
    if not protected then return true end
    local docs = require 'server.core.docs'
    local def = docs.type(protected.doc)
    return def and docs.canRead(a, def, protected.id) or false
end

-- Unprotected totals are exact; protected scans are capped at the latest 200.
function notify.unread(a, attempt)
    local generation, version, stamp = policy.generation, versions[a.citizenid] or 0, epoch
    local hit = counts[a.citizenid]
    if hit and hit.actor == a.generation and hit.version == version then return hit.count end
    local count = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_notifications WHERE citizenid = ? AND read_at IS NULL AND protected_ref IS NULL', { a.citizenid }) or 0
    local batch, refs, dependencies = {}, {}, {}
    for _, row in ipairs(MySQL.query.await('SELECT protected_ref FROM blue_mdt_notifications WHERE citizenid = ? AND read_at IS NULL AND protected_ref IS NOT NULL ORDER BY id DESC LIMIT 200', { a.citizenid }) or {}) do
        local ref = validate.json(row.protected_ref, nil)
        local def = ref and require('server.core.docs').type(ref.doc)
        if def then
            refs[#refs + 1] = ref
            dependencies[def.record .. ":" .. tostring(ref.id)] = true
            batch[def.record] = batch[def.record] or {}
            table.insert(batch[def.record], ref.id)
        end
    end
    for recordType, ids in pairs(batch) do require('server.core.records').envelopes(recordType, ids) end
    for _, ref in ipairs(refs) do if visible(a, ref) then count = count + 1 end end
    if stamp ~= epoch or generation ~= policy.generation or version ~= (versions[a.citizenid] or 0) or not actor.current(a) then
        return (attempt or 0) < 1 and notify.unread(a, 1) or 0
    end
    counts[a.citizenid] = { generation = generation, actor = a.generation, version = version, count = count, records = dependencies }
    return count
end

-- Delivery hints are sent only after the durable row commits.
local function deliver(citizenid, n)
    invalidate(citizenid)
    local src = actor.sourceOf(citizenid)
    local a = src and actor.get(src)
    if not a or a.citizenid ~= citizenid or not visible(a, n.protected) or not actor.current(a) then return end
    if api.isOpen(src) == 'mdt' then
        -- Send only an invalidation; list reauthorises before returning any protected data.
        api.push(src, 'notifications.changed', true)
    else
        TriggerClientEvent('ox_lib:notify', src, { title = 'MDT', description = n.title, type = 'inform' })
        if n.kind == 'hearing' and api.isOpen(src) == 'public' then api.push(src, 'courts.noticesChanged', true) end
    end
    return true
end

local function statement(citizenid, n)
    return { query = 'INSERT INTO blue_mdt_notifications (citizenid, kind, title, body, link, protected_ref) VALUES (?, ?, ?, ?, ?, ?)',
        values = { citizenid, n.kind:sub(1, 32), validate.text(n.title, 128, true), n.body and n.body:sub(1, 255) or nil,
            n.link and json.encode(n.link) or nil, n.protected and json.encode(n.protected) or nil } }
end

function notify.send(citizenid, n)
    local row = statement(citizenid, n)
    local id = MySQL.insert.await(row.query, row.values)
    if id and deliver(citizenid, n) then return id end
end

-- Add the inbox rows to a caller's transaction. Run the returned function once
-- after commit. A broken live channel cannot prevent delivery to other people.
function notify.enqueue(statements, recipients)
    for cid, n in pairs(recipients) do statements[#statements + 1] = statement(cid, n) end
    return function()
        for cid, n in pairs(recipients) do
            local ok, err = pcall(deliver, cid, n)
            if not ok then lib.print.error(('Live notification failed after commit: %s'):format(err)) end
        end
    end
end

-- Limited personal inboxes never return staff links, bodies or protected notices.
function notify.pending(citizenid, kind)
    return MySQL.query.await([[SELECT id, title, UNIX_TIMESTAMP(created_at) AS at FROM blue_mdt_notifications
        WHERE citizenid = ? AND kind = ? AND protected_ref IS NULL AND read_at IS NULL ORDER BY id DESC LIMIT 6]],
        { citizenid, kind }) or {}
end

function notify.acknowledge(citizenid, kind, id)
    MySQL.update.await([[UPDATE blue_mdt_notifications SET read_at = NOW()
        WHERE citizenid = ? AND kind = ? AND id = ? AND protected_ref IS NULL AND read_at IS NULL]], { citizenid, kind, id })
    invalidate(citizenid)
end

api.register('notifications.list', { read = true, offDuty = true, custom = true, reason = 'Only caller-owned notifications, with document policy at delivery.' }, function(a, data)
    local page = validate.page(data, 20)
    local rows = MySQL.query.await([[SELECT id, kind, title, body, link, protected_ref, UNIX_TIMESTAMP(created_at) AS at, read_at IS NOT NULL AS seen
        FROM blue_mdt_notifications WHERE citizenid = ? ORDER BY id DESC LIMIT ? OFFSET ?]], { a.citizenid, page.perPage, page.offset }) or {}
    local out = {}
    for _, row in ipairs(rows) do
        local protected = validate.json(row.protected_ref, nil)
        if visible(a, protected) then
            row.protected_ref = nil
            row.link = validate.json(row.link, nil)
            if protected then
                local def = require('server.core.records').type(require('server.core.docs').type(protected.doc).record)
                row.link = def.route and { page = def.route.page, params = { [def.route.param] = protected.id } } or nil
            end
            row.seen = row.seen == 1 or row.seen == true
            out[#out + 1] = row
        end
    end
    return { rows = out, unread = notify.unread(a) }
end)

api.register('notifications.read', { offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
    local id = validate.int(data.id, 1)

    if id then
        MySQL.update.await('UPDATE blue_mdt_notifications SET read_at = NOW() WHERE id = ? AND citizenid = ? AND read_at IS NULL', { id, a.citizenid })
    else
        MySQL.update.await('UPDATE blue_mdt_notifications SET read_at = NOW() WHERE citizenid = ? AND read_at IS NULL', { a.citizenid })
    end

    invalidate(a.citizenid)
    return true
end)

return notify
