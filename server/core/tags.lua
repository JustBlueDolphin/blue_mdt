-- Tags are managed objects: name, colour, description, which departments may apply them, whether they show
-- on public pages, and an optional ACL a viewer must also pass to see a record carrying the tag.
local validate = require 'server.core.validate'

local tags = {}
local copy = require 'server.core.copy'

---@class MdtTag
---@field id integer
---@field name string
---@field colour string
---@field description string?
---@field public boolean
---@field departments integer[]? nil means every department may use it
---@field acl MdtAcl? nil means the tag does not restrict access

---@type table<integer, MdtTag>
local byId = {}

function tags.reload()
    local fresh = {}

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_tags') or {}) do
        fresh[row.id] = {
            id = row.id,
            name = row.name,
            colour = row.colour,
            description = row.description,
            public = row.public == 1 or row.public == true,
            departments = validate.json(row.departments, nil),
            acl = validate.json(row.acl, nil),
        }
    end

    byId = fresh
    require('server.core.policy').changed()
end

---@param id integer
---@return MdtTag?
function tags.get(id)
    return copy(byId[id])
end

---@return table<integer, MdtTag>
function tags.all()
    return copy(byId)
end

---Whether the actor may put this tag on a record.
---@param actor MdtActor
---@param tag MdtTag
---@return boolean
function tags.usableBy(actor, tag)
    if actor.superadmin or not tag.departments then return true end

    for _, deptId in ipairs(actor.departments) do
        for i = 1, #tag.departments do
            if tag.departments[i] == deptId then return true end
        end
    end

    return false
end

---Tags as the NUI shows them. ACL contents are left out.
---@param tag MdtTag
---@return table
function tags.view(tag)
    return { id = tag.id, name = tag.name, colour = tag.colour, description = tag.description, public = tag.public, restricted = tag.acl ~= nil }
end

---Every tag the actor may apply.
---@param actor MdtActor
---@return table[]
function tags.usable(actor)
    local out = {}

    for _, tag in pairs(byId) do
        if tags.usableBy(actor, tag) and require('server.core.access').can(actor, 'tags.view', { type = 'tag', id = tag.id }) then out[#out + 1] = tags.view(tag) end
    end

    table.sort(out, function(a, b) return a.name < b.name end)

    return out
end

---The tag ids on a record.
---@param recordType string
---@param recordId string
---@return integer[]
function tags.of(recordType, recordId)
    local out = {}
    local rows = MySQL.query.await('SELECT tag_id FROM blue_mdt_record_tags WHERE record_type = ? AND record_id = ?', { recordType, recordId }) or {}

    for i = 1, #rows do
        if byId[rows[i].tag_id] then out[#out + 1] = rows[i].tag_id end
    end

    return out
end

---Replaces a record's tags with `ids`. Tags the actor may not use are kept as they were (neither added nor removed).
---@param actor MdtActor
---@param recordType string
---@param recordId string
---@param ids any untrusted list
---@return integer[] tags now on the record
local function setLocked(actor, recordType, recordId, ids)
    local access = require 'server.core.access'
    local records = require 'server.core.records'
    local def = records.type(recordType)
    if not def then return nil, 'no_permission' end
    -- Changing tags changes who may see the record: `.access`, plus `.seal` while sealed. The envelope read
    -- may await; the checks after it are synchronous, so nothing can land between them and the commit.
    local function allowed()
        local env, err = records.envelope(recordType, recordId)
        if not env then return nil, err == 'stale' and 'stale' or 'no_permission' end
        if not access.actor(actor) then return nil, 'session_changed' end
        if not access.can(actor, def.permission .. '.access', env)
            or env.visibility == 'sealed' and not access.can(actor, def.permission .. '.seal', env) then return nil, 'no_permission' end
        return true
    end
    local ok, err = allowed()
    if not ok then return nil, err end
    local requested = validate.list(ids, 32, function(v) return validate.int(v, 1) end)

    local current = tags.of(recordType, recordId)
    -- Roles, duty or a deny may have changed during that query (the record lock only stops record writes),
    -- and tags may have been reloaded: decide applicability only now, with nothing yielding until the commit.
    ok, err = allowed()
    if not ok then return nil, err end
    local wanted = {}
    for _, id in ipairs(requested) do
        local tag = byId[id]
        if tag and tags.usableBy(actor, tag) then wanted[id] = true end
    end
    local keep = {}
    for _, id in ipairs(current) do
        if wanted[id] or byId[id] and not tags.usableBy(actor, byId[id]) then keep[id] = true end
    end
    for id in pairs(wanted) do keep[id] = true end
    local queries = { { query = 'DELETE FROM blue_mdt_record_tags WHERE record_type = ? AND record_id = ?', values = { recordType, recordId } } }
    for id in pairs(keep) do
        queries[#queries + 1] = { query = 'INSERT INTO blue_mdt_record_tags (record_type, record_id, tag_id, added_by) VALUES (?, ?, ?, ?)', values = { recordType, recordId, id, actor.citizenid } }
    end
    if not MySQL.transaction.await(queries) then return nil, 'transaction_failed' end

    local out = {}
    for id in pairs(keep) do out[#out + 1] = id end
    table.sort(out)

    records.forget(recordType, recordId)
    require('server.core.policy').changed({ type = recordType, id = tostring(recordId) })
    return out
end

function tags.set(actor, recordType, recordId, ids)
    return require('server.core.serial')('record:' .. recordType .. '\0' .. tostring(recordId), setLocked, actor, recordType, recordId, ids)
end

return tags
