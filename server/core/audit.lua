-- The audit log. Writes are fire-and-forget; reads are paginated for the Management page.
local audit = {}

local MAX_DETAILS <const> = 8000

---@class MdtAuditEntry
---@field action string what happened, e.g. 'reports.edit' or 'record.view'
---@field permission string? the permission that was checked
---@field result boolean? whether it was allowed
---@field record { type: string, id: string|integer }?
---@field details table|string?

---@param actor MdtActor|table|nil who did it (nil for the system)
---@param entry MdtAuditEntry
function audit.log(actor, entry)
    local details = entry.details

    if type(details) == 'table' then details = json.encode(details) end
    if details and #details > MAX_DETAILS then details = details:sub(1, MAX_DETAILS) end

    local record = entry.record
    -- nil (an action, not an authorisation decision) stays NULL; `x == nil and nil or ...` would turn it into 0.
    local result = entry.result
    if result ~= nil then result = result and 1 or 0 end

    MySQL.insert([[INSERT INTO blue_mdt_audit (citizenid, name, department_id, action, permission, result, record_type, record_id, details)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)]], {
        actor and actor.citizenid or nil,
        actor and actor.name or nil,
        actor and actor.primary or nil,
        entry.action,
        entry.permission,
        result,
        record and record.type or nil,
        record and tostring(record.id) or nil,
        details,
    })
end

---What changed between two flat tables, as { field = { from, to } }. Nil when nothing did.
---@param before table?
---@param after table
---@return table<string, { [1]: any, [2]: any }>?
function audit.diff(before, after)
    local changes, any = {}, false
    before = before or {}

    for key, value in pairs(after) do
        local old = before[key]

        if type(value) == 'table' or type(old) == 'table' then
            if json.encode(old) ~= json.encode(value) then
                changes[key] = { old, value }
                any = true
            end
        elseif old ~= value then
            changes[key] = { old, value }
            any = true
        end
    end

    return any and changes or nil
end

---@class MdtAuditQuery
---@field actor string? citizenid
---@field action string? exact action, or a prefix ending in '.'
---@field recordType string?
---@field recordId string?
---@field from integer? unix seconds
---@field to integer? unix seconds

---@param query MdtAuditQuery
---@param page MdtPage
---@return table[] rows
---@return integer total
function audit.search(query, page)
    local action, prefix = query.action or '', ''

    if action:sub(-1) == '.' then
        prefix = action:gsub('[%%_\\]', '\\%0') .. '%'
        action = ''
    end

    -- '' / 0 means "no filter", so the statement stays fixed and every value is a parameter.
    local filter = {
        query.actor or '', query.actor or '',
        action, action,
        prefix, prefix,
        query.recordType or '', query.recordType or '',
        query.recordId or '', query.recordId or '',
        query.from or 0, query.from or 0,
        query.to or 0, query.to or 0,
    }

    local where = [[WHERE (? = '' OR citizenid = ?) AND (? = '' OR action = ?) AND (? = '' OR action LIKE ?)
        AND (? = '' OR record_type = ?) AND (? = '' OR record_id = ?)
        AND (? = 0 OR created_at >= FROM_UNIXTIME(?)) AND (? = 0 OR created_at <= FROM_UNIXTIME(?))]]

    local total = MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_audit ' .. where, filter) or 0

    local params = { table.unpack(filter) }
    params[#params + 1] = page.perPage
    params[#params + 1] = page.offset

    local rows = MySQL.query.await([[SELECT id, UNIX_TIMESTAMP(created_at) AS at, citizenid, name, department_id AS department,
        action, permission, result, record_type AS recordType, record_id AS recordId, details
        FROM blue_mdt_audit ]] .. where .. ' ORDER BY id DESC LIMIT ? OFFSET ?', params) or {}

    return rows, total
end

return audit
