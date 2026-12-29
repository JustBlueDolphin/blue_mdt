-- Management: departments, roles, the permission matrix, sharing rules, tags and the audit log viewer.
-- This is the only module that holds the management capability (raw department, permission and sharing
-- writes). Every callback still checks a registered management permission in the department it touches,
-- through mdt.can on that department's 'management_scope' record, so deny wins and authority stays local.
-- Changes to roles and permissions are tried on a copy first (modules/management/model.lua): nobody may set
-- what they do not hold, touch roles at or above their own rank, or leave a department without an administrator.
local mdt = require 'server.mdt'
local admin = mdt.management()
local model = require 'modules.management.model'

local validate = mdt.validate
local directory = mdt.directory

local SILENT <const> = { silent = true }
local CATEGORY <const> = 'Management'
local TYPES <const> = { police = true, doj = true, ems = true, civil = true, lawyer = true }
local SCOPE <const> = 'management_scope'
local CHUNK <const> = 500

mdt.permission('management.view', 'Open Management', 'See the Management page of your departments: details, roles, permissions, sharing and tags.', { category = CATEGORY })
mdt.permission('departments.manage', 'Edit department details', 'Change the name, short code, colour, logo and on-duty rule of your department.', { category = CATEGORY })
mdt.permission('departments.jobs', 'Map jobs', 'Choose which qbx jobs, from which grade, belong to your department.', { category = CATEGORY })
mdt.permission('roles.manage', 'Manage roles', 'Create, rename, reorder and delete department roles below your priority.', { category = CATEGORY })
mdt.permission('roles.assign', 'Assign roles', 'Give department employees roles below your priority or revoke individual assignments.', { category = CATEGORY })
mdt.permission('permissions.manage', 'Edit permissions', 'Grant and deny permissions for roles below your priority. You can only set what you hold.', { category = CATEGORY })
mdt.permission('sharing.manage', 'Share records', "Choose which other departments may read your department's records.", { category = CATEGORY })
mdt.permission('tags.manage', 'Manage tags', 'Create, edit and delete the tags your department uses.', { category = CATEGORY })
mdt.permission('audit.view', 'Read the audit log', "Read the audit log of your department's members.", { category = CATEGORY })

-- A department as a record owned by itself: mdt.can(a, perm, scope(id)) passes only when perm is held in
-- that very department (sharing never reaches it, because every management action is a write).
mdt.record(SCOPE, {
    label = 'Department administration',
    permission = 'management',
    envelope = function(id)
        local dept = directory.get(tonumber(id))
        return dept and { department = dept.id, visibility = 'internal' } or nil
    end,
    info = function(ids)
        local out = {}
        for _, id in ipairs(ids) do
            local dept = directory.get(tonumber(id))
            if dept then out[id] = { title = dept.name, subtitle = dept.short } end
        end
        return out
    end,
})

local function contains(list, value)
    for i = 1, #(list or {}) do
        if list[i] == value then return true end
    end
    return false
end

local function keys(set)
    local out = {}
    for k in pairs(set) do out[#out + 1] = k end
    table.sort(out, function(x, y) return tostring(x) < tostring(y) end)
    return out
end

---Runs one `IN (?)` query per chunk of `list` and concatenates the rows.
local function chunked(sql, list, prefix)
    local out = {}
    for i = 1, #list, CHUNK do
        local part = { table.unpack(list, i, math.min(#list, i + CHUNK - 1)) }
        local params = {}
        for _, v in ipairs(prefix or {}) do params[#params + 1] = v end
        params[#params + 1] = part
        -- Never judge a policy change against an incomplete set of employees or grants.
        for _, row in ipairs(assert(MySQL.query.await(sql, params))) do out[#out + 1] = row end
    end
    return out
end

local function scope(deptId)
    return { type = SCOPE, id = tostring(deptId) }
end

---Whether the actor holds a management permission in this department. Audited unless silent.
---@param a MdtActor
---@param perm string
---@param deptId integer
---@param silent boolean?
---@return boolean
local function may(a, perm, deptId, silent)
    return (mdt.can(a, perm, scope(deptId), silent and SILENT or nil))
end

---Departments whose Management page the actor may open.
---@param a MdtActor
---@return integer[]
local function viewable(a)
    if not a.superadmin then return mdt.granting(a, 'management.view') end

    local ids = {}
    for id in pairs(directory.all()) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

local function name(charinfo)
    local info = validate.json(charinfo, {})
    return ('%s %s'):format(info.firstname or '', info.lastname or ''):match('^%s*(.-)%s*$')
end

local function names(cids)
    local out = {}
    if #cids == 0 then return out end
    for _, row in ipairs(MySQL.query.await('SELECT citizenid, charinfo FROM players WHERE citizenid IN (?)', { cids }) or {}) do
        out[row.citizenid] = name(row.charinfo)
    end
    return out
end

local function registered()
    local out = {}
    for _, perm in ipairs(mdt.permissionList()) do out[#out + 1] = perm.name end
    return out
end

-- Pass private helpers only to this load. No capability or state escapes through require.
local shared = {
    mdt = mdt,
    admin = admin,
    model = model,
    validate = validate,
    directory = directory,
    SILENT = SILENT,
    TYPES = TYPES,
    SCOPE = SCOPE,
    CHUNK = CHUNK,
    contains = contains,
    keys = keys,
    chunked = chunked,
    may = may,
    viewable = viewable,
    names = names,
    registered = registered,
}
require('modules.management.policy')(shared)
require('modules.management.review')(shared)
require('modules.management.departments')(shared)
require('modules.management.roles')(shared)
require('modules.management.members')(shared)
require('modules.management.matrix')(shared)
require('modules.management.sharing')(shared)
require('modules.management.tags')(shared)
require('modules.management.audit')(shared)
