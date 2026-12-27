-- Made with AI. Public eligibility, form editing and response access are separate decisions.
local mdt = require 'server.mdt'
local policy = {}

function policy.summary(dept)
    return { id = dept.id, name = dept.name, short = dept.short, colour = dept.colour }
end

local function currentJob(a)
    if not a or not mdt.current(a) then return end
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local data = player and player.PlayerData
    local job = data and data.job
    if job and data.citizenid == a.citizenid and job.name == a.job and job.grade
        and job.grade.level == a.grade and (job.onduty == true) == a.onduty then return job end
end

local function granted(a, id, name)
    if a.superadmin then return true end
    for _, department in ipairs(mdt.granting(a, 'applications.' .. name)) do
        if department == id then return true end
    end
    return false
end

-- Role grants alone cannot put staff on duty in another department.
function policy.staff(a, id)
    if not a or not id or a.primary ~= id or not a.onduty then return end
    local membership = a.memberships[id]
    local dept = mdt.directory.get(id)
    if not membership or not membership.active or not membership.viaJob or not dept or not dept.jobs[a.job]
        or a.grade < dept.jobs[a.job] or not granted(a, id, 'view') then return end
    local edit = granted(a, id, 'edit')
    local context = {
        actor = a, dept = dept, roles = membership.roles, admin = a.superadmin or membership.admin,
        edit = edit, create = edit and granted(a, id, 'create'),
        read = granted(a, id, 'responses'), review = granted(a, id, 'review'),
    }
    if not currentJob(a) then return end
    return context
end

local function roleMatch(list, roles)
    if type(list) ~= 'table' then return false end
    for _, id in ipairs(list) do if roles[id] then return true end end
    return false
end

function policy.rights(ctx, form)
    if not ctx or not form or form.department_id ~= ctx.dept.id or form.department_type ~= ctx.dept.type then return end
    local owner = ctx.admin or ctx.actor.citizenid == form.created_by
    local edit = ctx.edit and (owner or form.editors.mode == 'department'
        or form.editors.mode == 'roles' and roleMatch(form.editors.ids, ctx.roles))
    local read = ctx.read and (ctx.admin or form.viewers.mode == 'department'
        or form.viewers.mode == 'reviewers' and ctx.review
        or form.viewers.mode == 'roles' and roleMatch(form.viewers.ids, ctx.roles))
    return { edit = edit, control = edit and owner, read = read, review = read and ctx.review }
end

-- Membership is checked against the live primary job. A public job audience does
-- not require duty. An MDT role must belong to a currently active membership.
function policy.eligible(a, form, dept)
    if not form or form.state ~= 'open' or not dept or dept.type ~= form.department_type
        or dept.id ~= form.department_id or not mdt.current(a) then return false end
    local audience = form.audience
    if audience.mode == 'everyone' then return true end
    local job = currentJob(a)
    if not job or type(audience.ids) ~= 'table' then return false end
    if audience.mode == 'jobs' then
        for _, name in ipairs(audience.ids) do if job.name == name then return true end end
    elseif audience.mode == 'roles' then
        for _, member in pairs(a.memberships) do
            if member.active and roleMatch(audience.ids, member.roles) then return true end
        end
    end
    return false
end

-- Only staff allowed to configure forms receive the list of jobs and roles.
function policy.choices(ctx)
    local jobs, roles, permitted = {}, {}, { jobs = {}, roles = {}, localRoles = {} }
    for name, job in pairs(exports.qbx_core:GetJobs()) do
        if type(name) == 'string' and #name <= 64 then
            jobs[#jobs + 1] = { id = name, label = (job.label or name) .. ' (' .. name .. ')' }
            permitted.jobs[name] = true
        end
    end
    for _, dept in ipairs(mdt.directory.summary()) do
        for _, role in ipairs(dept.roles) do
            roles[#roles + 1] = { id = role.id, department = dept.id, label = dept.short .. ' · ' .. role.name }
            permitted.roles[role.id] = true
            if dept.id == ctx.dept.id then permitted.localRoles[role.id] = true end
        end
    end
    local function ordered(x, y) return x.label < y.label or x.label == y.label and x.id < y.id end
    table.sort(jobs, ordered)
    table.sort(roles, ordered)
    return { jobs = jobs, roles = roles }, permitted
end

return policy
