-- Departments, their jobs, roles, grade mappings, individual role grants and role permissions.
-- All of it is small, so it lives in memory and is reloaded whole after every change.
local serverConfig = require 'config.server'
local validate = require 'server.core.validate'

---@class MdtRole
---@field id integer
---@field department integer
---@field name string
---@field rank integer
---@field colour string?
---@field admin boolean
---@field grades table<string, table<integer, true>> job -> grade -> true
---@field own table<string, boolean> permission -> true grant / false deny (explicit rows only)
---@field effective table<string, boolean> own settings plus everything inherited from lower ranks

---@class MdtDepartment
---@field id integer
---@field name string
---@field short string
---@field type 'police'|'doj'|'ems'|'civil'
---@field colour string
---@field logo string?
---@field requireDuty boolean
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

---Works out each role's effective permissions. A role inherits from the rank level just below it;
---within one rank level, deny wins.
---@param dept MdtDepartment
local function resolveInheritance(dept)
    table.sort(dept.roles, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.id < b.id
    end)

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
---Waits while another coroutine is inside departments.change. Permission checks call it first.
---@return boolean open false while a committed change is unpublished (the change's own coroutine is always open)
function departments.settled()
    while gate and gateHolder ~= coroutine.running() do Citizen.Await(gate) end
    return not unpublished or gateHolder == coroutine.running()
end

function departments.reload()
    local newById, newByJob, newRoles, newGrants = {}, {}, {}, {}

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_departments ORDER BY sort, id') or {}) do
        newById[row.id] = {
            id = row.id,
            name = row.name,
            short = row.short,
            type = TYPES[row.type] and row.type or 'civil',
            colour = row.colour,
            logo = row.logo,
            requireDuty = row.require_duty == 1 or row.require_duty == true,
            sort = row.sort,
            jobs = {},
            roles = {},
        }
    end

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_department_jobs') or {}) do
        local dept = newById[row.department_id]

        if dept then
            dept.jobs[row.job] = row.min_grade
            newByJob[row.job] = newByJob[row.job] or {}
            table.insert(newByJob[row.job], dept.id)
        end
    end

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_roles') or {}) do
        local dept = newById[row.department_id]

        if dept then
            local role = {
                id = row.id,
                department = dept.id,
                name = row.name,
                rank = row.rank,
                colour = row.colour,
                admin = row.is_admin == 1 or row.is_admin == true,
                grades = {},
                own = {},
                effective = {},
            }

            newRoles[role.id] = role
            dept.roles[#dept.roles + 1] = role
        end
    end

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_role_grades') or {}) do
        local role = newRoles[row.role_id]

        if role then
            role.grades[row.job] = role.grades[row.job] or {}
            role.grades[row.job][row.grade] = true
        end
    end

    for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_role_permissions') or {}) do
        local role = newRoles[row.role_id]
        if role then role.own[row.permission] = row.effect == 1 or row.effect == true end
    end

    for _, row in ipairs(MySQL.query.await('SELECT role_id, citizenid FROM blue_mdt_role_members') or {}) do
        if newRoles[row.role_id] then
            newGrants[row.citizenid] = newGrants[row.citizenid] or {}
            table.insert(newGrants[row.citizenid], row.role_id)
        end
    end

    local categories = require 'server.core.categories'
    local rules = categories.prepare(newById)
    for _, dept in pairs(newById) do resolveInheritance(dept) end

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
            roleList[i] = { id = role.id, name = role.name, rank = role.rank, colour = role.colour, admin = role.admin }
        end

        out[#out + 1] = {
            id = dept.id, name = dept.name, short = dept.short, type = dept.type, colour = dept.colour,
            logo = dept.logo, requireDuty = dept.requireDuty, sort = dept.sort, jobs = dept.jobs, roles = roleList,
        }
    end

    table.sort(out, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.id < b.id
    end)

    return out
end

-- Both tables have a unique display field as well as a stable seed key. A duplicate
-- insert can match either, so only the seed key may supply an id for a job or grade.
-- Let the database decide which names collide under its actual collation.
local function seedId(label, limit, suffixFormat, insert)
    for attempt = 1, 1000 do
        local suffix = attempt == 1 and '' or suffixFormat:format(attempt)
        local id = insert(validate.text(label, limit - #suffix) .. suffix)
        if id then return id end
    end
    error('cannot allocate a unique seed name for ' .. label)
end

local function seedJob(name, job, sort)
    -- The lowest grade gets the original title, independent of Qbox table order.
    -- Invalid levels must never become grade zero. Leave this job unmarked for a corrected restart.
    local levels, byLevel = {}, {}
    for key, grade in pairs(job.grades or {}) do
        local level = validate.int(key, 0, 255)
        if not level or byLevel[level] or type(grade) ~= 'table' then
            lib.print.warn(('skipping department seed for %s: invalid or duplicate grade %s'):format(name, tostring(key)))
            return false
        end
        levels[#levels + 1], byLevel[level] = level, grade
    end
    table.sort(levels)

    local seed = serverConfig.seed
    local deptType = seed.jobOverrides[name] or seed.jobTypes[job.type]
    local label = name == 'lawyer' and 'Defense' or validate.text(job.label, 64) or name
    local short = validate.text(seed.shortCodes[name], 12) or validate.text(name:upper(), 12) or 'MDT'
    local deptId = seedId(short, 12, '-%d', function(candidate)
        MySQL.insert.await([[INSERT INTO blue_mdt_departments (seed_job, name, short, type, colour, require_duty, sort)
            VALUES (?, ?, ?, ?, ?, 1, ?) ON DUPLICATE KEY UPDATE id = id]],
            { name, label, candidate, deptType, seed.colours[name] or '#1971c2', sort })
        return MySQL.scalar.await('SELECT id FROM blue_mdt_departments WHERE seed_job = ?', { name })
    end)
    MySQL.insert.await('INSERT INTO blue_mdt_department_jobs (department_id, job, min_grade) VALUES (?, ?, 0) ON DUPLICATE KEY UPDATE job = job', { deptId, name })

    local bossIsAdmin = name ~= 'lawyer' and seed.bossIsAdmin
    for _, level in ipairs(levels) do
        local grade = byLevel[level]
        local title = validate.text(grade.name, 48) or ('Grade %d'):format(level)
        local roleId = seedId(title, 48, ' (%d)', function(candidate)
            MySQL.insert.await([[INSERT INTO blue_mdt_roles (department_id, name, `rank`, is_admin, seed_grade)
                VALUES (?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE id = id]],
                { deptId, candidate, level, bossIsAdmin and grade.isboss and 1 or 0, level })
            return MySQL.scalar.await('SELECT id FROM blue_mdt_roles WHERE department_id = ? AND seed_grade = ?', { deptId, level })
        end)
        MySQL.insert.await('INSERT IGNORE INTO blue_mdt_role_grades (role_id, job, grade) VALUES (?, ?, ?)', { roleId, name, level })
    end
    return true
end

---First start: one department per qbx job of a seeded type, one role per grade.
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
        local done = MySQL.scalar.await('SELECT `value` FROM blue_mdt_meta WHERE `key` = ?', { 'seed:' .. name })
        if not done and seedJob(name, jobs[name], sort) then
            seeded = seeded + 1
            MySQL.query.await('INSERT INTO blue_mdt_meta (`key`, `value`) VALUES (?, NOW()) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)', { 'seed:' .. name })
        end
    end

    MySQL.query.await("INSERT INTO blue_mdt_meta (`key`, `value`) VALUES ('departments_seeded', NOW()) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)")
    if seeded > 0 then lib.print.info(('completed %d department seeds from qbx jobs'):format(seeded)) end

    return seeded > 0
end

return departments
