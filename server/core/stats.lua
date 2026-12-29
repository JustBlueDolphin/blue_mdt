-- Dashboard figures. The dashboard defines the slots it shows; the module that owns the data provides the
-- value. A slot nobody provides shows as "not installed".
--   mdt.stats.define('reports.week', { label = 'Reports this week', order = 10 })
--   mdt.stats.provide('reports.week', function(actor) return { value = 14, previous = 10 } end)
local access = require 'server.core.access'

local stats = {}

---@class MdtStatSlot
---@field key string
---@field label string
---@field order integer
---@field permission string? hidden from actors without it
---@field tone string? 'green' | 'amber' | 'red' | 'blue'
---@field provider (fun(actor: MdtActor): { value: number|string, previous: number?, hint: string? }?)?

---@type table<string, MdtStatSlot>
local slots = {}

---@param key string
---@param def { label: string, order: integer?, permission: string?, tone: string? }
function stats.define(key, def)
    local slot = slots[key] or { key = key }
    slot.label = def.label
    slot.order = def.order or 100
    slot.permission = def.permission or slot.permission
    slot.tone = def.tone or slot.tone
    slots[key] = slot
end

---@param key string
---@param fn fun(actor: MdtActor): { value: number|string, previous: number?, hint: string? }?
---@param permission string? only actors holding it see the figure
function stats.provide(key, fn, permission)
    local slot = slots[key] or { key = key, label = key, order = 100 }
    slot.provider = fn
    slot.permission = permission or slot.permission
    slots[key] = slot
end

---Every figure the actor may see, in order.
---@param a MdtActor
---@param defer string? Leave this slot for the caller to fill from its final list.
---@return table[]
---@return table? deferred entry, only when visible and installed
function stats.collect(a, defer)
    local list = {}

    for _, slot in pairs(slots) do list[#list + 1] = slot end
    table.sort(list, function(x, y) return x.order < y.order end)

    local out, deferred = {}, nil

    for _, slot in ipairs(list) do
        if not slot.permission or access.can(a, slot.permission) then
            local entry = { key = slot.key, label = slot.label, tone = slot.tone }

            if slot.provider and slot.key == defer then
                deferred = entry
            elseif slot.provider then
                -- Providers may await: the dashboard callback is a `read` callback, so a policy change during
                -- any provider rebuilds the whole reply (api.lua), not just this figure.
                local ok, result = pcall(slot.provider, a)

                if ok and result then
                    entry.value, entry.previous, entry.hint = result.value, result.previous, result.hint
                elseif not ok then
                    lib.print.error(('stat %s failed: %s'):format(slot.key, result))
                    entry.unavailable = true
                end
            else
                entry.unavailable = true
            end

            out[#out + 1] = entry
        end
    end

    return out, deferred
end

function stats.checkpoint()
    local saved = {}
    for name, def in pairs(slots) do
        local copy = {}
        for k, v in pairs(def) do copy[k] = v end
        saved[name] = copy
    end
    return function() slots = saved end
end

return stats
