-- Everything a module needs, in one require:   local mdt = require 'server.mdt'
-- See docs/MODULES.md.
local access = require 'server.core.access'
local actor = require 'server.core.actor'
local api = require 'server.core.api'
local permissions = require 'server.core.permissions'
local records = require 'server.core.records'
local docs = require 'server.core.docs'

local mdt = {
    config = require 'config.server',
    dispatchLink = require 'server.core.dispatchLink',
    shared = require 'config.shared',

    -- The one access check, and its list/SQL/public helpers.
    can = access.can,
    filter = access.filter,
    sqlFilter = access.sqlFilter,
    isPublic = access.isPublic,
    publicIds = access.publicIds,
    access = access,

    ---@type fun(src: integer): MdtActor?
    actor = actor.get,
    -- The departments in which an actor holds a permission right now.
    -- Closed policy (an unpublished change) grants nothing but to super-admins, like access.can (review mgmt-3 N2).
    granting = function(a, perm)
        if not require('server.core.departments').settled() and not (a and a.superadmin) then return {} end
        -- settled() may have waited out a change that replaced this actor: its cached grants are old (R4-1).
        if a and a.source and not actor.current(a) then return {} end
        return actor.granting(a, perm)
    end,
    ---@type fun(citizenid: string): integer?
    sourceOf = actor.sourceOf,
    -- Whether a kept actor is still that source's live actor (same character and generation).
    current = actor.current,
    -- Whether the source still plays the kept actor's character (survives a directory rebuild, not a switch).
    sameCharacter = function(a)
        local live = a and a.source and actor.get(a.source)
        return live ~= nil and live.citizenid == a.citizenid
    end,

    -- Registration: one line each.
    permission = permissions.register,
    callback = api.register,
    record = records.register,
    doc = docs.register,

    push = api.push,
    broadcast = api.broadcast, broadcastRecord = api.broadcastRecord, readers = api.readers, pushActors = api.pushActors,

    permissionList = permissions.list,
    records = {
        create = records.create, update = records.update, delete = records.delete, lock = records.lock, lockMany = records.lockMany,
        envelope = records.envelope, envelopes = records.envelopes, forget = records.forget,
        type = records.type, types = records.types, typeList = records.typeList,
        info = records.info, VISIBILITY = records.VISIBILITY,
    },
    docs = { html = docs.html, type = docs.type, publicHtml = docs.publicHtml, canRead = docs.canRead, lock = docs.lock },
    tags = (function()
        local t = require 'server.core.tags'
        return { get = t.get, all = t.all, usable = t.usable, usableBy = t.usableBy, view = t.view, of = t.of, set = t.set }
    end)(),
    revisions = require 'server.core.revisions',
    audit = require 'server.core.audit',
    validate = require 'server.core.validate',
    refs = require 'server.core.refs',
    units = require 'server.core.units',
    members = require 'server.core.members',
    stats = require 'server.core.stats',
    upload = require 'server.core.upload',
    notify = require 'server.core.notify',
    directory = (function()
        local d = require 'server.core.departments'
        local function copy(value)
            if type(value) ~= 'table' then return value end
            local out = {}; for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end
        return {
            get = function(id) return copy(d.get(id)) end,
            all = function() return copy(d.all()) end,
            role = function(id) return copy(d.role(id)) end,
            forJob = function(job, grade) return copy(d.forJob(job, grade)) end,
            summary = d.summary,
        }
    end)(),
    sharing = (function()
        local s = require 'server.core.sharing'
        return { allows = s.allows, ownersVisibleTo = s.ownersVisibleTo, matrix = s.matrix }
    end)(),

    ready = false,
}

---Tags everything registered next with this module's name (set by server/init.lua while a module loads).
local currentModule
function mdt.management()
    assert(currentModule == 'management', 'management capability is available only while loading management')
    return { departments = require 'server.core.departments', sharing = require 'server.core.sharing',
        categories = require 'server.core.categories', tags = require 'server.core.tags', permissions = permissions, api = api }
end
---This module's system writer (records.systemWriter): only while the module's server.lua loads, bound to it.
function mdt.system()
    assert(currentModule, 'mdt.system() is available only while a module loads')
    return records.systemWriter(currentModule)
end

---Whether a module loaded (after start-up; nil list while modules are still loading).
---@param name string
---@return boolean
function mdt.loaded(name)
    for _, loaded in ipairs(mdt.modules or {}) do if loaded == name then return true end end
    return false
end

local rollbacks
function mdt.setModule(name)
    currentModule = name
    if name then rollbacks = { permissions.checkpoint(), records.checkpoint(), docs.checkpoint(), mdt.stats.checkpoint(), mdt.upload.checkpoint() } end
    permissions.setModule(name)
    records.setModule(name)
    api.setModule(name)
    docs.setModule(name)
end

function mdt.finishModule(ok)
    api.finishModule(ok)
    if not ok then for _, undo in ipairs(rollbacks or {}) do undo() end end
    rollbacks = nil
end

return mdt
