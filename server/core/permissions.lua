-- The permission registry. A permission is `resource.action` (reports.view, court.seal). Modules register
-- theirs here with a label, description and category; the Management matrix lists whatever is registered.
local permissions = {}

---@class MdtPermission
---@field name string
---@field label string
---@field description string
---@field category string
---@field module string?
---@field default table<string, integer|false>? department type -> lowest role rank that gets it on first seed

---@type table<string, MdtPermission>
local registry = {}

---@type string[]
local order = {}

local currentModule

---Set while a module's server.lua loads, so its permissions are tagged with it.
---@param name string?
function permissions.setModule(name)
    currentModule = name
end

---@class MdtPermissionOptions
---@field category string? group on the Management page (defaults to the module's name)
---@field default table<string, integer|false>? e.g. { police = 0, doj = 1 }: on first seed, every role of that
---department type at or above that rank is granted it. Leave out for "nobody until granted".

---Registers one permission.
---```lua
---mdt.permission('reports.view', 'View reports', 'Open and read incident reports', { category = 'Records', default = { police = 0, doj = 0 } })
---```
---@param name string `resource.action`
---@param label string
---@param description string?
---@param options MdtPermissionOptions?
function permissions.register(name, label, description, options)
    assert(type(name) == 'string' and name:match('^[%w_]+%.[%w_%.]+$'), ('bad permission name %s'):format(name))

    options = options or {}

    if not registry[name] then order[#order + 1] = name end

    registry[name] = {
        name = name,
        label = label or name,
        description = description or '',
        category = options.category or currentModule or 'General',
        module = currentModule,
        default = options.default,
    }
end

---@param name string
---@return MdtPermission?
function permissions.get(name)
    return registry[name]
end

---@return boolean
function permissions.exists(name)
    return registry[name] ~= nil
end

---Every registered permission, in registration order.
---@return MdtPermission[]
function permissions.list()
    local out = {}

    for i = 1, #order do out[i] = registry[order[i]] end

    return out
end

---Gives each department the registered defaults of permissions that were never seeded before, once.
---@param departments MdtDepartmentStore
function permissions.seedDefaults(departments)
    local seeded = {}
    -- One department at a time: the whole table is over oxmysql's 1000-row warning on a seeded server.
    for _, dept in pairs(departments.all()) do
        local rows = MySQL.query.await('SELECT permission FROM blue_mdt_permission_seeds WHERE department_id = ?', { dept.id }) or {}
        for i = 1, #rows do seeded[rows[i].permission .. ':' .. dept.id] = true end
    end

    local inserts, marks = {}, {}

    for i = 1, #order do
        local perm = registry[order[i]]

        for _, dept in pairs(departments.all()) do
            if not seeded[perm.name .. ':' .. dept.id] then
                marks[#marks + 1] = { perm.name, dept.id }
                local minRank = perm.default and perm.default[dept.type]
                if minRank then
                    local lowest
                    for _, role in ipairs(dept.roles) do
                        if role.rank >= minRank and (not lowest or role.rank < lowest.rank) then lowest = role end
                    end
                    if lowest then inserts[#inserts + 1] = { lowest.id, perm.name } end
                end
            end
        end
    end

    if #inserts > 0 then
        MySQL.prepare.await('INSERT IGNORE INTO blue_mdt_role_permissions (role_id, permission, effect) VALUES (?, ?, 1)', inserts)
    end

    if #marks > 0 then
        MySQL.prepare.await('INSERT IGNORE INTO blue_mdt_permission_seeds (permission, department_id) VALUES (?, ?)', marks)
        lib.print.info(('seeded defaults for %d new permissions'):format(#marks))
    end

    return #marks > 0
end

function permissions.checkpoint()
    local savedOrder = {}
    for i, name in ipairs(order) do savedOrder[i] = name end
    local saved = {}
    for name, def in pairs(registry) do
        local copy = {}
        for k, v in pairs(def) do copy[k] = v end
        saved[name] = copy
    end
    return function() registry = saved; order = savedOrder end
end

return permissions
