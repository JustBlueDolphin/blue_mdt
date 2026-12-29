-- Live documents: one room per document, relayed through the server.
--   NUI (Tiptap + Yjs) -> client -> blue_mdt:docs:update -> here (permission, size, rate) -> collab.js (merge)
--   -> the room's other editors.
-- Awareness (carets, selections, typing) goes the same way; the server stamps each editor's real name and
-- colour onto it, so nobody can pose as someone else. Changed documents are saved every docs.saveEvery
-- seconds (Yjs state + sanitised HTML + text + references) and snapshotted into revisions every
-- docs.revisionEvery seconds, on Ctrl+S, and when the last editor leaves.
local serverConfig = require 'config.server'
local validate = require 'server.core.validate'
local actor = require 'server.core.actor'
local access = require 'server.core.access'
local records = require 'server.core.records'
local audit = require 'server.core.audit'
local api = require 'server.core.api'

local docs = {}
local copy = require 'server.core.copy'
local serial = require 'server.core.serial'
local policy = require 'server.core.policy'

local config = serverConfig.docs
local collab = exports[GetCurrentResourceName()]

local COLOURS <const> = { '#f06595', '#4dabf7', '#69db7c', '#ffd43b', '#ff922b', '#b197fc', '#3bc9db', '#ff8787', '#94d82d', '#e599f7', '#74c0fc', '#ffa94d' }

---@class MdtDocType
---@field name string
---@field label string
---@field record string record type whose envelope (department, visibility, ACL) guards the document
---@field view string permission to read it
---@field edit string permission to edit it
---@field public boolean? may be rendered on public pages when its record is public
---@field canEdit (fun(actor: MdtActor, id: string): boolean, string?)? workflow state on top of `edit` (e.g. not while approved); may await
---@field module string?

---@type table<string, MdtDocType>
local types = {}
local currentModule

function docs.setModule(name)
    currentModule = name
end

---Registers a document field.
---```lua
---mdt.doc('report.body', { label = 'Report', record = 'report', view = 'reports.view', edit = 'reports.edit' })
---```
---@param name string `<module>.<field>`
---@param def table see MdtDocType
function docs.register(name, def)
    assert(type(name) == 'string' and name:match('^[%w_]+%.[%w_]+$') and #name <= 48, ('bad document type %s'):format(name))
    assert(type(def.record) == 'string' and type(def.view) == 'string' and type(def.edit) == 'string',
        ('document type %s needs record, view and edit'):format(name))
    assert(def.canEdit == nil or type(def.canEdit) == 'function', ('document type %s: canEdit must be a function'):format(name))

    def = copy(def)
    def.name = name
    def.label = def.label or name
    def.module = def.module or currentModule
    types[name] = def
end

function docs.types() return copy(types) end

function docs.type(name)
    return copy(types[name])
end

---@class MdtRoomMember
---@field cid string
---@field name string
---@field colour string
---@field edit boolean

---@class MdtRoom
---@field key string
---@field def MdtDocType
---@field recordId string
---@field members table<integer, MdtRoomMember>
---@field count integer
---@field dirty boolean
---@field contributors table<string, string>
---@field revisionAt integer
---@field editedSinceRevision boolean
---@field mentions table<string, true>?

---@type table<string, MdtRoom>
local rooms = {}
---@type table<integer, table<string, true>>
local memberOf = {}
local transfer = { bytes = 0 }
-- A chunked update that gets no new part for this long is dropped, so one editor can't hold the transfer buffer.
local TRANSFER_STALE_MS <const> = 30000

local function clearTransfer(m)
    if m and m.transfer then
        transfer.bytes = transfer.bytes - m.transfer.size
        m.transfer = nil
    end
end

---@param room MdtRoom
---@return table
local function target(room)
    return { type = room.def.record, id = room.recordId }
end

---@param room MdtRoom
---@return table[]
local function presence(room)
    local out = {}

    for src, m in pairs(room.members) do
        out[#out + 1] = { source = src, cid = m.cid, name = m.name, colour = m.colour, edit = m.edit }
    end

    table.sort(out, function(a, b) return a.name < b.name end)

    return out
end

-- A list can supply a batched envelope. access.can verifies its provenance and
-- freshness, including after a title query invalidates a previously read record.
function docs.canRead(a, def, id, options, env)
    local parent = records.type(def.record)
    if not parent then return false, 'not_found' end
    local err
    if not env or env.type ~= def.record or env.id ~= tostring(id) then
        env, err = records.envelope(def.record, id)
    end
    if not env then return false, err or 'not_found' end
    local ok, reason = access.can(a, parent.permission .. '.view', env, options)
    if not ok then return false, reason end
    if def.view == parent.permission .. '.view' then return true end
    return access.can(a, def.view, env, options)
end

local function authorised(room, src)
    local m = room.members[src]
    while room.members[src] == m and m do
        local a = actor.get(src)
        if not a or m.cid ~= a.citizenid then return false end
        local ok, err = docs.canRead(a, room.def, room.recordId, { silent = true })
        if err == 'stale' or actor.get(src) ~= a then Wait(0)
        else
            if ok then m.generation = a.generation end
            return ok
        end
    end
    return false
end

-- The type's workflow predicate. An error refuses (fails closed) and is logged.
local function predicate(def, a, id)
    if not def.canEdit then return true end
    local ok, allowed, reason = pcall(def.canEdit, a, id)
    if not ok then lib.print.error(('canEdit of %s failed: %s'):format(def.name, allowed)); return false end
    return allowed == true, reason
end

-- Edit rights for a member, from that member's live actor: the `edit` permission on the record, then the
-- type's canEdit. Stale reads and same-character actor refreshes are uncertainty, never a denial; only a
-- definite answer returns.
local function editable(room, src)
    local m = room.members[src]
    while m and room.members[src] == m do
        local a = actor.get(src)
        if not a or m.cid ~= a.citizenid then return false end
        -- The predicate can yield: a seal/ACL/tag change meanwhile moves the epoch, and the whole check reruns.
        local stamp = policy.epoch
        local ok, reason = access.can(a, room.def.edit, target(room), { silent = true })
        if ok and reason ~= 'stale' then ok, reason = docs.canRead(a, room.def, room.recordId, { silent = true }) end
        if ok and reason ~= 'stale' then ok, reason = predicate(room.def, a, room.recordId) end
        if reason ~= 'stale' and policy.epoch == stamp and actor.get(src) == a and room.members[src] == m then return ok == true end
        Wait(0)
    end
    return false
end

-- Whether `src` still plays the character that holds membership `m`. Every room-targeted send checks it right
-- before sending: a replaced character never receives the old room key or token (mgmt-6 R6-2).
local function same(src, m)
    local live = m and actor.get(src)
    return live ~= nil and live ~= false and live.citizenid == m.cid
end

local function relay(room, except, event, value)
    local snapshot = {}
    for src, m in pairs(room.members) do snapshot[#snapshot + 1] = { src, m } end
    for _, entry in ipairs(snapshot) do
        local src, m = entry[1], entry[2]
        if room.members[src] == m and src ~= except and authorised(room, src) then
            if m.delivering then TriggerLatentClientEvent(event, src, 200000, room.key, value, { token = m.token, policy = policy.generation })
            end -- Before ready, the snapshot includes the update; after ready, relay immediately.

        end
    end
end

local function pushPresence(room)
    relay(room, nil, 'blue_mdt:client:docPresence', presence(room))
end

local function definitions() return types end

-- Pass private helpers only to this load. No capability or state escapes through require.
local shared = {
    validate = validate,
    actor = actor,
    access = access,
    records = records,
    audit = audit,
    api = api,
    docs = docs,
    serial = serial,
    policy = policy,
    config = config,
    collab = collab,
    COLOURS = COLOURS,
    rooms = rooms,
    memberOf = memberOf,
    transfer = transfer,
    TRANSFER_STALE_MS = TRANSFER_STALE_MS,
    clearTransfer = clearTransfer,
    target = target,
    presence = presence,
    authorised = authorised,
    editable = editable,
    same = same,
    relay = relay,
    pushPresence = pushPresence,
    definitions = definitions,
}
require('server.core.docs.persistence')(shared)
require('server.core.docs.locks')(shared)
require('server.core.docs.sessions')(shared)
require('server.core.docs.render')(shared)
require('server.core.docs.updates')(shared)
require('server.core.docs.maintenance')(shared)

function docs.checkpoint()
    local saved = {}
    for name, def in pairs(types) do
        local copy = {}
        for k, v in pairs(def) do copy[k] = v end
        saved[name] = copy
    end
    return function() types = saved end
end

return docs
