-- Which department sees which other department's records, per record type. One-way rules; a mutual
-- share is two rules. A rule for a type beats the '*' rule; with neither, config defaultSharing decides
-- by department type. A department always sees its own records.
local serverConfig = require 'config.server'
local departments = require 'server.core.departments'

local sharing = {}

---@type table<string, table<integer, table<integer, boolean>>> type -> owner -> viewer -> allowed
local rules = {}

function sharing.reload()
    local fresh = {}

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_sharing') or {}) do
        fresh[row.record_type] = fresh[row.record_type] or {}
        fresh[row.record_type][row.owner_id] = fresh[row.record_type][row.owner_id] or {}
        fresh[row.record_type][row.owner_id][row.viewer_id] = row.allowed == 1 or row.allowed == true
    end

    rules = fresh
    require('server.core.policy').changed()
end

---@param recordType string
---@param owner integer
---@param viewer integer
---@return boolean? allowed nil when no rule exists
local function rule(recordType, owner, viewer)
    local t = rules[recordType]
    local o = t and t[owner]

    return o and o[viewer]
end

---Whether `viewer` may see `owner`'s records of `recordType`.
---@param recordType string
---@param owner integer
---@param viewer integer
---@return boolean
function sharing.allows(recordType, owner, viewer)
    if owner == viewer then return true end

    local specific = rule(recordType, owner, viewer)
    if specific ~= nil then return specific end

    local any = rule('*', owner, viewer)
    if any ~= nil then return any end

    local o, v = departments.get(owner), departments.get(viewer)
    if not o or not v then return false end

    local defaults = serverConfig.defaultSharing[o.type]

    return defaults and defaults[v.type] == true or false
end

---Every department whose `recordType` records at least one of `viewers` may see.
---@param recordType string
---@param viewers integer[]
---@return integer[]
function sharing.ownersVisibleTo(recordType, viewers)
    local out = {}

    for ownerId in pairs(departments.all()) do
        for i = 1, #viewers do
            if sharing.allows(recordType, ownerId, viewers[i]) then
                out[#out + 1] = ownerId
                break
            end
        end
    end

    return out
end

---The full matrix for one record type, for the Management page: owner -> viewer -> { allowed, source }.
---@param recordType string
---@return table
function sharing.matrix(recordType)
    local out = {}

    for ownerId in pairs(departments.all()) do
        local row = {}

        for viewerId in pairs(departments.all()) do
            local explicit = rule(recordType, ownerId, viewerId)

            row[tostring(viewerId)] = {
                allowed = sharing.allows(recordType, ownerId, viewerId),
                explicit = explicit,
            }
        end

        out[tostring(ownerId)] = row
    end

    return out
end

---Sets or clears (allowed = nil) one rule.
---@param recordType string
---@param owner integer
---@param viewer integer
---@param allowed boolean?
function sharing.set(recordType, owner, viewer, allowed)
    if allowed == nil then
        MySQL.query.await('DELETE FROM blue_mdt_sharing WHERE record_type = ? AND owner_id = ? AND viewer_id = ?', { recordType, owner, viewer })
    else
        MySQL.query.await([[INSERT INTO blue_mdt_sharing (record_type, owner_id, viewer_id, allowed) VALUES (?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE allowed = VALUES(allowed)]], { recordType, owner, viewer, allowed and 1 or 0 })
    end

    sharing.reload()
end

return sharing
