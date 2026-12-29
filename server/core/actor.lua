-- Who a player is to the MDT: their department memberships, roles, rank and super-admin status.
-- Cached per player; cleared when their job, grade or duty changes, and for everyone when roles change.
local serverConfig = require 'config.server'
local departments = require 'server.core.departments'

---@class MdtMembership
---@field department integer
---@field active boolean false while off duty in a department that requires duty
---@field rank integer highest rank among the roles held there
---@field roles table<integer, true>
---@field admin boolean holds an admin role there
---@field viaJob boolean membership comes from the qbx job (not only an individual grant)

---@class MdtActor
---@field source integer
---@field citizenid string
---@field name string
---@field job string
---@field jobLabel string
---@field grade integer
---@field gradeKnown boolean Qbox supplied a level for the selected job
---@field gradeLabel string
---@field onduty boolean
---@field superadmin boolean
---@field memberships table<integer, MdtMembership>
---@field departments integer[] active memberships, primary first
---@field primary integer? the department of the job, else the first active one
---@field member boolean has any membership, active or not
---@field perms table<string, integer[]> cache: permission -> active departments granting it

local actor = {}

-- Callers have already checked this job's minimum grade. Return the automatic
-- role and an explicit assignment separately, as both can apply at once.
function actor.jobRole(dept, role, citizenid, job, grade)
    if dept.roleBased then
        local jobs = role.jobMembers and role.jobMembers[citizenid]
        return role.defaultRole == true, jobs ~= nil and jobs[job] == true
    end
    local grades = role.grades[job]
    return grades ~= nil and grades[grade] == true, false
end

-- Browsers need their own source for live document rooms, permissions, rate limits and tabs.
-- Never reuse a player's network ID or inherit a server ACE from a browser connection.
local browsers = {}

function actor.isBrowser(src)
    return type(src) == 'number' and src >= 1000000
end

---@type table<integer, MdtActor>
local cache = {}
local listeners = {}
local blocked, generations = {}, {}
local nextGeneration = 0
local function advance(src)
    nextGeneration = nextGeneration + 1
    generations[src] = nextGeneration
end

---@param fn fun(source: integer?) called with the player, or nil when everyone was cleared
function actor.onInvalidate(fn)
    listeners[#listeners + 1] = fn
end

local function notify(src)
    for i = 1, #listeners do listeners[i](src) end
end

---@param src integer
---@return boolean
local function isSuperAdmin(src, citizenid)
    local config = serverConfig.superAdmin
    if config.citizenids[citizenid] then return true end

    return config.ace and IsPlayerAceAllowed(tostring(src), config.ace) or false
end

-- An incomplete job snapshot during a transfer is not a grade-zero hire.
local function jobLevel(job)
    local level = type(job.grade) == 'table' and job.grade.level
    if job.name and type(level) == 'number' and level >= 0 and level % 1 == 0 then return level end
end

---@param src integer
---@return MdtActor?
local function build(src, data)
    if not data.citizenid then return nil end
    local job = data.job or {}
    local level = jobLevel(job)
    local grade = level or 0
    local onduty = job.onduty == true
    local charinfo = data.charinfo or {}
    local browser = browsers[src]

    ---@type MdtActor
    local self = {
        source = src,
        generation = generations[src] or 0,
        citizenid = data.citizenid,
        name = ('%s %s'):format(charinfo.firstname or '', charinfo.lastname or ''):match('^%s*(.-)%s*$'),
        job = job.name or 'unemployed',
        jobLabel = job.label or '',
        grade = grade,
        gradeKnown = level ~= nil,
        gradeLabel = type(job.grade) == 'table' and job.grade.name or '',
        onduty = onduty,
        superadmin = not browser and isSuperAdmin(src, data.citizenid),
        web = browser ~= nil,
        gameSource = browser and browser.gameSource,
        webDesk = browser and browser.desk == true,
        memberships = {},
        departments = {},
        member = false,
        perms = {},
    }

    local function membership(deptId, viaJob)
        local m = self.memberships[deptId]

        if not m then
            local dept = departments.get(deptId)
            if not dept then return nil end

            m = { department = deptId, active = onduty or not dept.requireDuty or (viaJob and self.webDesk) == true,
                rank = -1, roles = {}, admin = false, viaJob = viaJob }
            self.memberships[deptId] = m
        end

        m.viaJob = m.viaJob or viaJob

        return m
    end

    local function addRole(m, role)
        m.roles[role.id] = true
        if role.rank > m.rank then m.rank = role.rank end
        if role.admin then m.admin = true end
    end

    for _, deptId in ipairs(departments.forJob(self.job)) do
        local dept = departments.get(deptId)

        local minimum = dept and dept.jobs[self.job]
        if minimum and (not dept.roleBased or self.gradeKnown) and grade >= minimum then
            local m = membership(deptId, true)
            self.primary = self.primary or deptId

            for _, role in ipairs(dept.roles) do
                -- Only the selected Qbox job activates a scoped assignment.
                local automatic, assigned = actor.jobRole(dept, role, self.citizenid, self.job, grade)
                if automatic or assigned then addRole(m, role) end
            end
        end
    end

    for _, roleId in ipairs(departments.grantedRoles(self.citizenid)) do
        local role = departments.role(roleId)
        local m = role and membership(role.department, false)
        if m then addRole(m, role) end
    end

    for deptId, m in pairs(self.memberships) do
        self.member = true
        if m.rank < 0 then m.rank = 0 end

        if m.active then
            if deptId == self.primary then
                table.insert(self.departments, 1, deptId)
            else
                self.departments[#self.departments + 1] = deptId
            end
        end
    end

    if not self.primary or not self.memberships[self.primary].active then self.primary = self.departments[1] end

    return self
end

-- Only the server's authenticated browser bridge supplies these snapshots. Refreshes
-- replace the actor if a job, grade, duty status or connection has changed.
function actor.bindBrowser(src, data, gameSource, desk)
    assert(actor.isBrowser(src) and data.citizenid and data.job)
    local old = browsers[src]
    assert(not old or old.data.citizenid == data.citizenid)
    browsers[src] = { data = data, gameSource = gameSource, desk = desk }
    if old and (old.gameSource ~= gameSource or old.desk ~= desk or old.data.job.name ~= data.job.name
        or old.data.job.grade.level ~= data.job.grade.level or old.data.job.onduty ~= data.job.onduty) then
        actor.invalidate(src)
    end
end

function actor.unbindBrowser(src)
    if not actor.isBrowser(src) then return end
    browsers[src], cache[src], generations[src] = nil, nil, nil
end

-- A Qbox notification can arrive after the live job has changed. Recheck
-- named assignments immediately, including entry into a newly eligible job.
-- Legacy departments continue to refresh on their normal Qbox events.
local function changedJob(a, job)
    job = job or {}
    local name = job.name or 'unemployed'
    local level = jobLevel(job)
    if a.job == name and a.grade == (level or 0) and a.gradeKnown == (level ~= nil)
        and a.onduty == (job.onduty == true) then return false end
    for id in pairs(a.memberships) do
        local dept = departments.get(id)
        if dept and dept.roleBased then return true end
    end
    for _, id in ipairs(departments.forJob(name)) do
        local dept = departments.get(id)
        if dept and dept.roleBased then return true end
    end
    return false
end

---The actor for a player, built on first use.
---@param src integer
---@return MdtActor?
function actor.get(src)
    if actor.isBrowser(src) then
        local link = browsers[src]
        if not link then return nil end
        local data = link.data
        if link.gameSource then
            local player = exports.qbx_core:GetPlayer(link.gameSource)
            local current = player and player.PlayerData
            local job = current and current.job
            if blocked[link.gameSource] or not job or current.citizenid ~= data.citizenid or current.license ~= data.license
                or job.name ~= data.job.name or not job.grade or job.grade.level ~= data.job.grade.level
                or (job.onduty == true) ~= data.job.onduty then return nil end
        end
        if not generations[src] then advance(src) end
        if not cache[src] then cache[src] = build(src, data) end
        return cache[src]
    end
    local player = exports.qbx_core:GetPlayer(src)
    if blocked[src] then
        local b = blocked[src]
        local loggedIn = Player(src).state.isLoggedIn == true
        if not loggedIn then b.sawLoggedOut = true end
        local cid = player and player.PlayerData.citizenid
        if not cid or cid == b.citizenid and not (b.sawLoggedOut and loggedIn) then return nil end
        blocked[src] = nil
    end
    if not player or not player.PlayerData.citizenid then return nil end
    if not generations[src] then advance(src) end
    local cached = cache[src]
    if cached and cached.citizenid == player.PlayerData.citizenid and cached.generation == (generations[src] or 0) then
        -- Staff rank can change without a job event (ACE granted or taken at runtime): rebuild then.
        if cached.superadmin == isSuperAdmin(src, cached.citizenid) and not changedJob(cached, player.PlayerData.job) then return cached end
        actor.invalidate(src)
    end

    local generation = generations[src] or 0
    local built = build(src, player.PlayerData)
    if blocked[src] or generation ~= (generations[src] or 0) then return nil end
    cache[src] = built

    return built
end

---The departments in which this actor currently holds `perm`. Deny wins inside a department.
---@param self MdtActor
---@param perm string
---@return integer[]
function actor.granting(self, perm)
    if not require('server.core.permissions').exists(perm) or actor.denied(self, perm) then return {} end
    local cached = self.perms[perm]
    if cached then return cached end

    local out = {}

    for _, deptId in ipairs(self.departments) do
        local m = self.memberships[deptId]

        local dept = departments.get(deptId)
        local granted, denied = m.admin or (dept and dept.everyone and dept.everyone[perm]), false
        for roleId in pairs(m.roles) do
            local role = departments.role(roleId)
            local effect = role and role.effective[perm]
            if effect == false then denied = true elseif effect == true then granted = true end
        end
        if granted and not denied then out[#out + 1] = deptId end
    end

    self.perms[perm] = out

    return out
end

---An explicit deny in any membership wins, including named/author reads.
function actor.denied(self, perm)
    if self.superadmin then return false end
    for _, membership in pairs(self.memberships) do
        for roleId in pairs(membership.roles) do
            local role = departments.role(roleId)
            if role and role.effective[perm] == false then return true end
        end
    end
    return false
end

---Every role id the actor holds in active departments.
---@param self MdtActor
---@return table<integer, true>
function actor.roles(self)
    local out = {}

    for _, deptId in ipairs(self.departments) do
        for roleId in pairs(self.memberships[deptId].roles) do out[roleId] = true end
    end

    return out
end

---@param src integer
function actor.invalidate(src)
    cache[src] = nil
    advance(src)
    notify(src)
end

function actor.clear()
    for src in pairs(cache) do advance(src) end
    cache = {}
    notify(nil)
end

---@param citizenid string
---@return integer? source
function actor.sourceOf(citizenid)
    local player = exports.qbx_core:GetPlayerByCitizenId(citizenid)

    return player and player.PlayerData.source or nil
end

departments.onChange(actor.clear)

AddEventHandler('QBCore:Server:OnJobUpdate', function(src) actor.invalidate(src) end)
AddEventHandler('qbx_core:server:onGroupUpdate', function(src) actor.invalidate(src) end)
AddEventHandler('QBCore:Server:SetDuty', function(src) actor.invalidate(src) end)
local function logout(src)
    local player = exports.qbx_core:GetPlayer(src)
    blocked[src] = blocked[src] or { citizenid = player and player.PlayerData.citizenid, generation = generations[src] or 0 }
    if Player(src).state.isLoggedIn ~= true then blocked[src].sawLoggedOut = true end
    actor.invalidate(src)
    TriggerEvent('blue_mdt:logout', src)
end

function actor.current(a)
    local live = a and actor.get(a.source)
    return live ~= nil and live.citizenid == a.citizenid and live.generation == a.generation
end

AddEventHandler('QBCore:Server:OnPlayerUnload', logout)
AddEventHandler('qbx_core:server:playerLoggedOut', logout)
-- This is Qbox's server-local creation event; the similarly named OnPlayerLoaded is client traffic.
AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
    local src = player.PlayerData.source
    blocked[src] = nil
    actor.invalidate(src)
end)
AddEventHandler('playerDropped', function()
    local src = source
    logout(src)
    blocked[src], generations[src] = nil, nil
end)

return actor
