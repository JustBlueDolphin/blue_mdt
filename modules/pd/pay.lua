-- Made with AI. Keep grades in Qbox. Only title and payment are managed here.
-- Qbox overwrites entire grades, so clone the current definition and verify each write.
local mdt = require 'server.mdt'
local policy = require 'modules.pd.policy'
local employment = require 'modules.pd.employment'
local pay = {}
local restoring = false

local function whole(n, maximum)
    return type(n) == 'number' and n >= 0 and n <= maximum and math.tointeger(n)
end

local function cap()
    return whole((mdt.config.policeGrades or {}).maxPayment, 2147483647) or 10000
end

local function text(value, low, high, multiline)
    if type(value) ~= 'string' or #value > high * 4 or value:find('[%z\1-\8\11\12\14-\31\127]') then return end
    if not multiline and value:find('%c') then return end
    local clean = value:match('^%s*(.-)%s*$')
    local length = utf8.len(clean)
    if length and length >= low and length <= high then return clean end
end

local function getJob(name)
    local ok, job = pcall(function() return exports.qbx_core:GetJob(name) end)
    if ok and job and job.grades then return job end
end

-- A shared job pays everyone in that job. Never let one of two departments manage it,
-- nor reassign a business service's separate wage schedule.
local function definition(dept, name)
    if not dept or dept.type ~= 'police' or not dept.jobs[name] or name == 'unemployed' then return end
    local mapped = mdt.directory.forJob(name)
    if #mapped ~= 1 or mapped[1] ~= dept.id then return end
    local job = getJob(name)
    if not job or job.isBusiness or (job.type ~= 'leo' and mdt.config.seed.jobOverrides[name] ~= 'police') then return end
    local status = GetResourceState('blue_business')
    if status == 'starting' then return end
    if status == 'started' then
        local ok, business = pcall(function() return exports.blue_business:IsBusiness(name) end)
        if not ok or business ~= false then return end
    end
    return job
end

function pay.allowed(a, dept)
    if not employment.allowed(a, dept, 'pay', 'business.wages') then return false end
    local job = definition(dept, a.job)
    local grade = job and job.grades[a.grade]
    return grade ~= nil and grade.isboss == true
end

local function snapshot(grade)
    return { name = grade.name, payment = grade.payment }
end

local function same(grade, other)
    return grade and other and grade.name == other.name and grade.payment == other.payment
end

local function protected(grade, row)
    return (grade.isboss == true) ~= (row.boss == 1) or (grade.bankAuth == true) ~= (row.bank == 1)
end

local function supported(grade)
    return grade and text(grade.name, 1, 96) and whole(grade.payment, 2147483647)
end

local function saved(job)
    local result = {}
    local rows = MySQL.query.await('SELECT * FROM blue_mdt_pd_pay WHERE job = ?', { job })
    for _, row in ipairs(rows) do result[row.grade_level] = row end
    return result
end

local function describe(a, dept, level, grade, previous)
    local row = previous and previous.enabled == 1 and previous
    local lock
    if not supported(grade) then lock = 'Unsupported Qbox pay or title'
    elseif row and row.department_id ~= dept.id then lock = 'Originally managed by another department'
    elseif not a.superadmin then
        if level >= a.grade then lock = 'Your job grade or higher'
        elseif grade.isboss or grade.bankAuth then lock = 'Boss or bank access'
        elseif not dept.roleBased then
            for _, role in ipairs(dept.roles) do
                if role.grades[a.job] and role.grades[a.job][level]
                    and (role.admin or role.rank >= a.memberships[dept.id].rank) then lock = 'Protected access role' end
            end
        end
    end
    -- Older mappings can already exclude an active override. Keep every
    -- ownership and rank check, and allow only its explicit retirement.
    local resetOnly = false
    if not lock and level < dept.jobs[a.job] then
        if row then resetOnly = true else lock = 'Outside this department' end
    end
    local original = row and { name = row.base_name, payment = row.base_pay }
    local conflict = row and (protected(grade, row) or not same(grade, { name = row.title, payment = row.payment }))
    return {
        level = level, name = grade.name, payment = grade.payment, version = previous and previous.version or 0,
        boss = grade.isboss == true, bank = grade.bankAuth == true, original = original,
        lock = lock, resetOnly = resetOnly, conflict = conflict == true,
    }
end

local function read(a, data)
    local dept, err = policy.scope(a, data.department, 'pd', 'pay')
    if not dept then return nil, err end
    if restoring or not pay.allowed(a, dept) then return nil, 'no_permission' end
    local rows = saved(a.job)
    local job = definition(dept, a.job)
    if not job or not pay.allowed(a, dept) then return nil, 'no_permission' end
    local grades = {}
    for level, grade in pairs(job.grades) do
        if whole(level, 2147483647) then grades[#grades + 1] = describe(a, dept, level, grade, rows[level]) end
    end
    table.sort(grades, function(l, r) return l.level < r.level end)
    return { job = a.job, label = job.label, grades = grades, maximum = cap() }
end

-- No file commit. Nil is the normal return, including on some invalid inputs.
local function apply(name, level, grade, to)
    local copy = {}
    for key, value in pairs(grade) do copy[key] = value end
    copy.name, copy.payment = to.name, to.payment
    local ok = pcall(function() exports.qbx_core:UpsertJobGrade(name, level, copy, false) end)
    local job = getJob(name)
    local result = job and job.grades[level]
    return ok and same(result, to) and result.isboss == grade.isboss and result.bankAuth == grade.bankAuth
end

local function revert(name, level, before, to)
    local job = getJob(name)
    local grade = job and job.grades[level]
    if same(grade, before) then return end
    if not same(grade, to) or not apply(name, level, grade, before) then
        lib.print.error(('PD payroll needs manual reconciliation for %s grade %s'):format(name, level))
    end
end

local function persist(a, dept, info, old, to, reset)
    local base = info.original or info
    local params = {
        dept.id, info.version + 1, reset and 0 or 1, base.name, base.payment, to.name, to.payment,
        info.boss and 1 or 0, info.bank and 1 or 0, a.citizenid, os.time(), a.job, info.level,
    }
    if old then
        params[#params + 1] = info.version
        return MySQL.update.await([[UPDATE blue_mdt_pd_pay SET department_id = ?, version = ?, enabled = ?,
            base_name = ?, base_pay = ?, title = ?, payment = ?, boss = ?, bank = ?, updated_by = ?, updated_at = ?
            WHERE job = ? AND grade_level = ? AND version = ?]], params) == 1
    end
    return MySQL.update.await([[INSERT INTO blue_mdt_pd_pay
        (department_id, version, enabled, base_name, base_pay, title, payment, boss, bank, updated_by, updated_at, job, grade_level)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)]], params) == 1
end

local function change(a, data)
    local dept, err = policy.scope(a, data.department, 'pd', 'pay')
    if not dept then return nil, err end
    if not pay.allowed(a, dept) then return nil, 'no_permission' end
    local level, expected = whole(data.level, 2147483647), data.expected
    local reason = text(data.reason, 3, 500, true)
    if not level or not reason or data.job ~= a.job or type(expected) ~= 'table' or data.confirm ~= true
        or data.isboss ~= nil or data.bankAuth ~= nil or type(data.reset) ~= 'boolean' then return nil, 'bad_request' end
    local nextName, payment = text(data.name, 1, 64), whole(data.payment, cap())
    if not data.reset and (not nextName or not payment) then return nil, 'bad_request' end

    local result, failure = mdt.records.lockMany({ { 'management_scope', 'all' }, { 'pd_job', a.job }, { 'pd', dept.id } }, function()
        local previous = saved(a.job)[level]
        local job = definition(dept, a.job)
        if restoring or not job or not pay.allowed(a, dept) then return nil, 'no_permission' end
        local grade = job.grades[level]
        if not grade then return nil, 'stale' end
        local info = describe(a, dept, level, grade, previous)
        if info.lock or (info.resetOnly and not data.reset) then return nil, 'above_rank' end
        if not same(info, expected) or expected.version ~= info.version or expected.bank ~= info.bank
            or expected.boss ~= info.boss or expected.conflict ~= info.conflict then return nil, 'stale' end
        local before, after = snapshot(grade), { name = nextName, payment = payment }
        if data.reset then
            if not info.original then return nil, 'stale' end
            -- If a server owner edited the grade outside the MDT, keep their current
            -- values and retire the conflicting override instead of overwriting them.
            after = info.conflict and before or info.original
        elseif info.conflict then return nil, 'stale' end
        -- A different grade may have claimed the original title since the override.
        -- Retiring an external conflict does not write a title to Qbox.
        if not info.conflict then
            for n, other in pairs(job.grades) do
                if level ~= n and type(other.name) == 'string' and other.name:lower() == after.name:lower() then
                    return nil, 'name_taken'
                end
            end
            if not data.reset and same(grade, after) then return nil, 'unchanged' end
        end
        if not same(before, after) and not apply(a.job, level, grade, after) then
            revert(a.job, level, before, after)
            return nil, 'pay_failed'
        end
        local ok, written = pcall(persist, a, dept, info, previous, after, data.reset)
        if not ok or not written then
            revert(a.job, level, before, after)
            return nil, 'pay_failed'
        end
        mdt.audit.log(a, { action = 'pd.pay', result = true, record = { type = 'management_scope', id = dept.id },
            details = { job = a.job, department = dept.id, level = level, before = before, after = after,
                reason = reason, reset = data.reset, external = info.conflict } })
        return { level = level, name = after.name, payment = after.payment, version = info.version + 1 }
    end)
    if not result then return nil, failure end
    -- Qbox refreshes online actors in this job, including the manager who submitted
    -- the form. Confirm the write even if the outer callback now sees a new session.
    local token = type(data.commit) == 'string' and #data.commit <= 40 and data.commit:match('^[%w%-]+$')
    if token and mdt.sameCharacter(a) then mdt.push(a.source, 'management.committed', { commit = token, result = result }) end
    mdt.broadcast('pd.changed', { department = dept.id }, function(viewer) return policy.current(viewer, dept) end)
    mdt.broadcast('roster.changed', {}, function(viewer)
        return mdt.can(viewer, 'roster.view', nil, { silent = true, nowatch = true })
    end)
    return result
end

local function restoreOne(row)
    local dept = mdt.directory.get(row.department_id)
    local job = definition(dept, row.job)
    local grade = job and job.grades[row.grade_level]
    if not supported(grade) or row.grade_level < dept.jobs[row.job] or protected(grade, row)
        or not whole(row.payment, cap()) or not text(row.title, 1, 64) then return false end
    local desired = { name = row.title, payment = row.payment }
    if same(grade, desired) then return true end
    if not same(grade, { name = row.base_name, payment = row.base_pay }) then return false end
    return apply(row.job, row.grade_level, grade, desired)
end

-- Once the resource is ready, the same locks also cover a core restart during an edit.
function pay.restore()
    if restoring then return end
    restoring = true
    local ok = pcall(function()
        for _, row in ipairs(MySQL.query.await('SELECT * FROM blue_mdt_pd_pay WHERE enabled = 1')) do
            local success, applied = pcall(restoreOne, row)
            if not success or not applied then
                lib.print.warn(('Skipped PD pay override for %s grade %s. Check its job, department and current grade.'):format(row.job, row.grade_level))
            end
        end
    end)
    restoring = false
    if not ok then lib.print.error('Could not load saved PD rank titles and pay. Check the database and restart the MDT.') end
    return ok
end

function pay.start()
    pay.restore()
    AddEventHandler('onServerResourceStart', function(name)
        -- Group management can reload its stored Qbox definitions at startup.
        -- restoreOne still leaves any genuinely conflicting external edit alone.
        if name == 'qbx_core' or name == 'blue_business' or name == 'qbx_management' then
            mdt.records.lock('management_scope', 'all', pay.restore)
        end
    end)
end

function pay.register()
    mdt.permission('pd.pay', 'Edit police ranks and pay', 'Change titles and paycheck amounts for existing grades in your police job. Requires boss authority.',
        { category = 'PD Management' })
    mdt.callback('pd.grades', { read = true, perm = 'pd.pay' }, read)
    mdt.callback('pd.pay', { perm = 'pd.pay' }, change)
end

return pay
