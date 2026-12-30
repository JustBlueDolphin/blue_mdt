-- Departments, their jobs, default roles, individual assignments and role permissions.
-- All of it is small, so it lives in memory and is reloaded whole after every change.
local serverConfig = require 'config.server'
local validate = require 'server.core.validate'

---@class MdtRole
---@field id integer
---@field department integer
---@field name string
---@field rank integer
---@field legacyRank integer? immutable rank used only for legacy ACLs
---@field colour string?
---@field admin boolean
---@field defaultRole boolean
---@field seedKey integer? stable seed identity, independent of display priority
---@field jobMembers table<string, table<string, true>> citizenid -> jobs for which the role is assigned
---@field grades table<string, table<integer, true>> job -> grade -> true
---@field own table<string, boolean> permission -> true grant / false deny (explicit rows only)
---@field effective table<string, boolean> Everyone and the role's own settings

---@class MdtDepartment
---@field id integer
---@field name string
---@field short string
---@field type 'police'|'doj'|'ems'|'civil'
---@field colour string
---@field logo string?
---@field requireDuty boolean
---@field roleBased boolean
---@field sort integer
---@field jobs table<string, integer> job -> min grade
---@field roles MdtRole[] ascending rank

---@class MdtDepartmentStore
local departments = {}

local TYPES <const> = { police = true, doj = true, ems = true, civil = true, lawyer = true }
departments.TYPES = TYPES

---@type table<integer, MdtDepartment>
local byId = {}
---@type table<string, integer[]> job -> department ids
local byJob = {}
---@type table<integer, MdtRole>
local roles = {}
---@type table<string, integer[]> citizenid -> role ids granted individually
local grants = {}

local listeners = {}

---Runs `fn` after every reload (permission caches clear here).
---@param fn fun()
function departments.onChange(fn)
    listeners[#listeners + 1] = fn
end

---@param t table
---@return table
local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

---Priority orders the roles. It never grants permissions under the explicit role policy.
---@param dept MdtDepartment
local function resolveRoles(dept)
    table.sort(dept.roles, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.id < b.id
    end)

    if dept.roleBased then
        for _, role in ipairs(dept.roles) do
            role.effective = copy(dept.everyone or {})
            for permission, effect in pairs(role.own) do role.effective[permission] = effect end
        end
        return
    end

    -- Legacy snapshots only. Startup upgrades every persisted department before opening the MDT.
    local below = copy(dept.everyone or {})
    local i = 1

    while i <= #dept.roles do
        local rank = dept.roles[i].rank
        local level = {}
        local j = i

        while j <= #dept.roles and dept.roles[j].rank == rank do
            local role = dept.roles[j]
            local effective = copy(below)

            for perm, effect in pairs(role.own) do
                if effective[perm] ~= false then effective[perm] = effect end
            end

            role.effective = effective

            for perm, effect in pairs(role.own) do
                if level[perm] == nil or effect == false then level[perm] = effect end
            end

            j = j + 1
        end

        local nextBelow = copy(below)
        for perm, effect in pairs(level) do
            if nextBelow[perm] ~= false then nextBelow[perm] = effect end
        end
        below = nextBelow

        i = j
    end
end

local gate, gateHolder
-- Set between a committed policy write and its successful publication (reload). While set, non-super-admin
-- permission checks outside the change refuse (`policy_unavailable`): a failed reload fails closed.
local unpublished = false
---Runs `fn` (a policy change's transaction and reloads) while every permission check in any other
---coroutine waits, so nothing is decided on the old directory after the change commits. One change at a time.
---Inside, call departments.committed() once the transaction commits and departments.published() once every
---reload worked; a change that commits without publishing leaves policy closed until a later change publishes.
function departments.change(fn, ...)
    local co = coroutine.running()
    if gateHolder == co then return fn(...) end
    while gate do Citizen.Await(gate) end
    local p = promise.new()
    gate, gateHolder = p, co
    local result = table.pack(pcall(fn, ...))
    gate, gateHolder = nil, nil
    p:resolve(true)
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end
function departments.committed() unpublished = true end
function departments.published() unpublished = false end
-- Dispatch roster checks run synchronously. Defer the lookup until publication completes.
function departments.available() return gate == nil and not unpublished end
---Waits while another coroutine is inside departments.change. Permission checks call it first.
---@return boolean open false while a committed change is unpublished (the change's own coroutine is always open)
function departments.settled()
    while gate and gateHolder ~= coroutine.running() do Citizen.Await(gate) end
    return not unpublished or gateHolder == coroutine.running()
end

-- Only SQL NULL is unrestricted. A malformed scope cannot silently become a manual grant.
local function jobScope(raw)
    assert(type(raw) == 'string' and raw:match('^%s*%['), 'invalid role job scope')
    local list = json.decode(raw)
    assert(type(list) == 'table' and #list > 0, 'invalid role job scope')
    local jobs = {}
    for i = 1, #list do
        local job = list[i]
        assert(type(job) == 'string' and validate.text(job, 50) == job, 'invalid scoped job')
        jobs[job] = true
    end
    return jobs
end

function departments.reload()
    local newById, newByJob, newRoles, newGrants, defaults = {}, {}, {}, {}, {}

    for _, row in ipairs(assert(MySQL.query.await('SELECT * FROM blue_mdt_departments ORDER BY sort, id'))) do
        assert(row.access_version == nil or row.access_version == 0 or row.access_version == 1, 'unsupported department access version')
        newById[row.id] = {
            id = row.id,
            name = row.name,
            short = row.short,
            type = TYPES[row.type] and row.type or 'civil',
            colour = row.colour,
            logo = row.logo,
            requireDuty = row.require_duty == 1 or row.require_duty == true,
            roleBased = row.access_version == 1,
            sort = row.sort,
            jobs = {},
            roles = {},
        }
    end

    for _, row in ipairs(assert(MySQL.query.await('SELECT * FROM blue_mdt_department_jobs'))) do
        local dept = newById[row.department_id]

        if dept then
            dept.jobs[row.job] = row.min_grade
            newByJob[row.job] = newByJob[row.job] or {}
            table.insert(newByJob[row.job], dept.id)
        end
    end

    for _, row in ipairs(assert(MySQL.query.await('SELECT * FROM blue_mdt_roles'))) do
        local dept = newById[row.department_id]

        if dept then
            local role = {
                id = row.id,
                department = dept.id,
                name = row.name,
                rank = row.rank,
                legacyRank = row.legacy_rank,
                colour = row.colour,
                admin = row.is_admin == 1 or row.is_admin == true,
                defaultRole = dept.roleBased and (row.is_default == 1 or row.is_default == true),
                seedKey = row.seed_grade,
                jobMembers = {},
                grades = {},
                own = {},
                effective = {},
            }

            if role.defaultRole then
                assert(not role.admin, 'an administrator role cannot be a job default')
                assert(not defaults[dept.id], 'a department can have only one job default')
                defaults[dept.id] = role.id
            end
            newRoles[role.id] = role
            dept.roles[#dept.roles + 1] = role
        end
    end

    for _, row in ipairs(assert(MySQL.query.await('SELECT * FROM blue_mdt_role_grades'))) do
        local role = newRoles[row.role_id]

        if role and not newById[role.department].roleBased then
            role.grades[row.job] = role.grades[row.job] or {}
            role.grades[row.job][row.grade] = true
        end
    end

    for _, row in ipairs(assert(MySQL.query.await('SELECT * FROM blue_mdt_role_permissions'))) do
        local role = newRoles[row.role_id]
        if role then role.own[row.permission] = row.effect == 1 or row.effect == true end
    end

    for _, row in ipairs(assert(MySQL.query.await('SELECT role_id, citizenid, job_scope FROM blue_mdt_role_members'))) do
        local role = newRoles[row.role_id]
        if role and row.job_scope ~= nil then
            role.jobMembers[row.citizenid] = jobScope(row.job_scope)
        elseif role then
            newGrants[row.citizenid] = newGrants[row.citizenid] or {}
            table.insert(newGrants[row.citizenid], row.role_id)
        end
    end

    local categories = require 'server.core.categories'
    local rules = categories.prepare(newById)
    for _, dept in pairs(newById) do resolveRoles(dept) end

    byId, byJob, roles, grants = newById, newByJob, newRoles, newGrants
    categories.publish(rules)

    for i = 1, #listeners do listeners[i]() end
end

---@return table<integer, MdtDepartment>
function departments.all()
    return byId
end

---@param id integer?
---@return MdtDepartment?
function departments.get(id)
    return id and byId[id]
end

---@param id integer?
---@return MdtRole?
function departments.role(id)
    return id and roles[id]
end

---@param job string
---@return integer[]
function departments.forJob(job)
    return byJob[job] or {}
end

---@param citizenid string
---@return integer[]
function departments.grantedRoles(citizenid)
    return grants[citizenid] or {}
end

---Department list for the NUI: no permission data.
---@return table[]
function departments.summary()
    local out = {}

    for _, dept in pairs(byId) do
        local roleList = {}

        for i, role in ipairs(dept.roles) do
            roleList[i] = { id = role.id, name = role.name, rank = role.rank, colour = role.colour, admin = role.admin,
                defaultRole = role.defaultRole }
        end

        out[#out + 1] = {
            id = dept.id, name = dept.name, short = dept.short, type = dept.type, colour = dept.colour,
            logo = dept.logo, requireDuty = dept.requireDuty, sort = dept.sort, jobs = dept.jobs, roles = roleList,
            roleBased = dept.roleBased,
        }
    end

    table.sort(out, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.id < b.id
    end)

    return out
end

-- Signed seed identities in the existing unique column cannot collide with old Qbox
-- grade keys (0..255). Renaming or reordering a role never changes its seed identity.
departments.SEED = { base = -1, supervisor = -2, command = -3 }

-- Display names and seed identities each have a unique index. Only the stable identity
-- can confirm a successful insert when a custom name already exists.
local function seedId(label, limit, suffixFormat, insert)
    for attempt = 1, 1000 do
        local suffix = attempt == 1 and '' or suffixFormat:format(attempt)
        local row = insert(validate.text(label, limit - #suffix) .. suffix)
        if row then return row end
    end
    error('cannot allocate a unique seed name for ' .. label)
end

local function query(sql, values)
    return assert(MySQL.query.await(sql, values), 'department seed query failed')
end

local function seedJob(name, job, sort)
    local seed = serverConfig.seed
    local deptType = seed.jobOverrides[name] or seed.jobTypes[job.type]
    local label = name == 'lawyer' and 'Defense' or validate.text(job.label, 64) or name
    local short = validate.text(seed.shortCodes[name], 12) or validate.text(name:upper(), 12) or 'MDT'
    local function existing()
        return query('SELECT id, short, access_version FROM blue_mdt_departments WHERE seed_job = ?', { name })[1]
    end
    local dept = existing() or seedId(short, 12, '-%d', function(candidate)
        query([[INSERT INTO blue_mdt_departments (seed_job, name, short, type, colour, require_duty, sort, access_version)
            VALUES (?, ?, ?, ?, ?, 1, ?, 1) ON DUPLICATE KEY UPDATE id = id]],
            { name, label, candidate, deptType, seed.colours[name] or '#1971c2', sort })
        return existing()
    end)
    -- An interrupted legacy seed belongs to the converter. Never add a default to that department.
    if dept.access_version == 0 then return end
    assert(dept.access_version == 1, 'unsupported department seed version')
    query('INSERT INTO blue_mdt_department_jobs (department_id, job, min_grade) VALUES (?, ?, 0) ON DUPLICATE KEY UPDATE job = job',
        { dept.id, name })

    local keys = departments.SEED
    local function role(title, priority, key, admin, automatic)
        seedId(title, 48, ' (%d)', function(candidate)
            query([[INSERT INTO blue_mdt_roles (department_id, name, `rank`, is_admin, seed_grade, is_default)
                VALUES (?, ?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE id = id]],
                { dept.id, candidate, priority, admin, key, automatic })
            return query('SELECT id FROM blue_mdt_roles WHERE department_id = ? AND seed_grade = ?', { dept.id, key })[1]
        end)
    end
    role(dept.short, 0, keys.base, 0, 1)
    role('Supervisor', 5, keys.supervisor, 0, 0)
    role('Command', 10, keys.command, 1, 0)
end

---One department per configured Qbox job. Only the base role is automatic.
---@return boolean seeded
function departments.seedIfEmpty()
    local seed = serverConfig.seed
    local jobs = exports.qbx_core:GetJobs()
    local names, seeded = {}, 0

    for name, job in pairs(jobs) do
        if seed.jobOverrides[name] or seed.jobTypes[job.type] then names[#names + 1] = name end
    end

    table.sort(names)

    for sort, name in ipairs(names) do
        local key = { 'seed:' .. name }
        if not query('SELECT `value` FROM blue_mdt_meta WHERE `key` = ?', key)[1] then
            seedJob(name, jobs[name], sort)
            query('INSERT INTO blue_mdt_meta (`key`, `value`) VALUES (?, NOW()) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)', key)
            seeded = seeded + 1
        end
    end

    query("INSERT INTO blue_mdt_meta (`key`, `value`) VALUES ('departments_seeded', NOW()) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)")
    if seeded > 0 then lib.print.info(('completed %d department seeds from qbx jobs'):format(seeded)) end

    return seeded > 0
end

return departments
