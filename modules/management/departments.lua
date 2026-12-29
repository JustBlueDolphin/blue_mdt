return function(shared)
    local mdt = shared.mdt
    local admin = shared.admin
    local model = shared.model
    local validate = shared.validate
    local directory = shared.directory
    local TYPES = shared.TYPES
    local CHUNK = shared.CHUNK
    local contains = shared.contains
    local keys = shared.keys
    local may = shared.may
    local viewable = shared.viewable
    local owed = shared.owed
    local scheduleRetry = shared.scheduleRetry
    local publish = shared.publish
    local locked = shared.locked
    local committed = shared.committed
    local writing = shared.writing
    local commit = shared.commit
    local shape = shared.shape
    local change = shared.change
    local qbxJobs = shared.qbxJobs
    local validJob = shared.validJob

    -- ── Departments ──────────────────────────────────────────────────────────────────────────────────────

    local function departmentView(a, dept)
        local jobs = {}
        for job, minGrade in pairs(dept.jobs) do jobs[#jobs + 1] = { job = job, minGrade = minGrade } end
        table.sort(jobs, function(x, y) return x.job < y.job end)

        local roles = {}
        for _, role in ipairs(dept.roles) do
            local grades = {}
            for job, set in pairs(dept.roleBased and {} or role.grades) do
                for grade in pairs(set) do grades[#grades + 1] = { job = job, grade = grade } end
            end
            table.sort(grades, function(x, y) return x.job == y.job and x.grade < y.grade or x.job < y.job end)
            roles[#roles + 1] = { id = role.id, name = role.name, rank = role.rank, colour = role.colour,
                admin = role.admin, defaultRole = role.defaultRole == true, grades = grades }
        end

        local m = a.memberships[dept.id]

        return {
            id = dept.id, name = dept.name, short = dept.short, type = dept.type, colour = dept.colour, logo = dept.logo,
            requireDuty = dept.requireDuty, sort = dept.sort, jobs = jobs, roles = roles, roleBased = dept.roleBased == true,
            rank = m and m.active and m.rank or nil,
            can = {
                manage = may(a, 'departments.manage', dept.id, true),
                jobs = may(a, 'departments.jobs', dept.id, true),
                roles = may(a, 'roles.manage', dept.id, true),
                assign = may(a, 'roles.assign', dept.id, true),
                permissions = may(a, 'permissions.manage', dept.id, true),
                sharing = may(a, 'sharing.manage', dept.id, true),
                tags = may(a, 'tags.manage', dept.id, true),
                audit = a.superadmin or contains(mdt.granting(a, 'audit.view'), dept.id),
                delete = a.superadmin,
            },
        }
    end

    local function installedTables(names)
        local rows = MySQL.query.await([[SELECT TABLE_NAME AS name FROM information_schema.TABLES
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN (?)]], { names })
        local found = {}
        for _, row in ipairs(rows) do found[row.name:lower()] = true end
        return found
    end

    -- PD can be disabled after an override was saved. Check the installed table
    -- even then. Job managers only need the affected levels, never amounts.
    local function payOverrides()
        if not installedTables({ 'blue_mdt_pd_pay' }).blue_mdt_pd_pay then return {} end
        return MySQL.query.await([[SELECT department_id, job, grade_level FROM blue_mdt_pd_pay
            WHERE enabled = 1 ORDER BY job, grade_level]])
    end

    mdt.callback('management.overview', { read = true, perm = 'management.view' }, function(a)
        local out = {}
        for _, id in ipairs(viewable(a)) do
            local dept = directory.get(id)
            if dept then out[#out + 1] = departmentView(a, dept) end
        end
        table.sort(out, function(x, y) return x.sort == y.sort and x.id < y.id or x.sort < y.sort end)

        local types = {}
        for kind in pairs(TYPES) do types[#types + 1] = kind end
        table.sort(types)

        local editable, overrides = {}, {}
        for _, dept in ipairs(out) do
            if dept.can.jobs or a.superadmin then editable[dept.id] = true end
        end
        if next(editable) then
            for _, row in ipairs(payOverrides()) do
                if editable[row.department_id] then
                    overrides[#overrides + 1] = { department = row.department_id, job = row.job, level = row.grade_level }
                end
            end
        end
        return { departments = out, superadmin = a.superadmin, jobs = qbxJobs(), types = types,
            payOverrides = overrides, tagsEditable = admin.tags ~= nil and admin.tags.reload ~= nil }
    end)

    ---Validated department fields from the payload. Missing fields stay nil (keep the current value).
    local function departmentFields(data)
        local fields = {}

        if data.name ~= nil then
            fields.name = validate.text(data.name, 64)
            if not fields.name then return nil, 'bad_name' end
        end
        if data.short ~= nil then
            local short = validate.text(data.short, 12)
            short = short and short:upper()
            if not short or not short:match('^[%w%-]+$') then return nil, 'bad_short' end
            fields.short = short
        end
        if data.type ~= nil then
            fields.type = validate.enum(data.type, TYPES)
            if not fields.type then return nil, 'bad_request' end
        end
        if data.colour ~= nil then
            fields.colour = validate.colour(data.colour)
            if not fields.colour then return nil, 'bad_colour' end
        end
        if data.logo ~= nil then
            if data.logo == '' or data.logo == false then
                fields.logo = false
            else
                fields.logo = validate.imageUrl(data.logo)
                if not fields.logo then return nil, 'bad_url' end
            end
        end
        if data.requireDuty ~= nil then fields.requireDuty = validate.bool(data.requireDuty) end

        return fields
    end

    local function shortTaken(short, exceptId)
        for id, dept in pairs(directory.all()) do
            if id ~= exceptId and dept.short:upper() == short then return true end
        end
        return false
    end

    local function createDepartment(a, data, fields)
        if not a.superadmin then return nil, 'no_permission' end
        if not fields.name or not fields.short or not fields.type then return nil, 'bad_request' end
        local first
        if data.administrator ~= nil and data.administrator ~= '' then
            first = validate.citizenid(data.administrator)
            if not first then return nil, 'bad_request' end
        end

        return locked(function()
            if shortTaken(fields.short) then return nil, 'short_taken' end
            if first then
                first = MySQL.scalar.await('SELECT citizenid FROM players WHERE citizenid = ?', { first })
                if not first then return nil, 'unknown_person' end
            end

            local sort = 0
            for _, dept in pairs(directory.all()) do sort = math.max(sort, dept.sort or 0) end

            -- Every value is listed (NULLIF turns '' into NULL): a nil would leave a hole and shift the rest.
            local saved, failure = writing(a, function()
                local ok, id = pcall(MySQL.insert.await, [[INSERT INTO blue_mdt_departments (name, short, type, colour, logo, require_duty, sort, access_version)
                VALUES (?, ?, ?, ?, NULLIF(?, ''), ?, ?, ?)]], {
                    fields.name, fields.short, fields.type, fields.colour or '#1971c2', fields.logo or '',
                    fields.requireDuty == false and 0 or 1, sort + 1, 1,
                })
                if not ok then
                    if tostring(id):find('Duplicate entry', 1, true) then return nil, 'short_taken' end
                    error(id, 0)
                end
                if not id then return nil, 'transaction_failed' end
                admin.departments.committed()
                owed.departments, owed.seed = true, true
                scheduleRetry()

                -- Stable seed ids identify permission presets independently of names or priority.
                local seeds = admin.departments.SEED
                local baseName = fields.short
                if baseName == 'SUPERVISOR' or baseName == 'COMMAND' then baseName = 'Member' end
                local seedRole = 'INSERT INTO blue_mdt_roles (department_id, name, `rank`, is_admin, is_default, seed_grade) VALUES (?, ?, ?, ?, ?, ?)'
                local statements = {
                    { query = seedRole, values = { id, baseName, 0, 0, 1, seeds.base } },
                    { query = seedRole, values = { id, 'Supervisor', 5, 0, 0, seeds.supervisor } },
                    { query = seedRole, values = { id, 'Command', 10, 1, 0, seeds.command } },
                }
                if first then
                    -- The creator explicitly chose a bootstrap administrator before any jobs were mapped.
                    statements[#statements + 1] = { query = [[INSERT INTO blue_mdt_role_members (role_id, citizenid, granted_by, job_scope)
                SELECT id, ?, ?, NULL FROM blue_mdt_roles WHERE department_id = ? AND seed_grade = ? AND is_admin = 1]], values = { first, a.citizenid, id, seeds.command } }
                end
                if not MySQL.transaction.await(statements) then
                    MySQL.query.await('DELETE FROM blue_mdt_departments WHERE id = ?', { id })
                    if not publish() then return nil, 'reload_failed' end
                    return nil, 'transaction_failed'
                end
                if not publish({ 'departments', 'seed' }) then return nil, 'reload_failed' end
                return id
            end)
            if not saved then return nil, failure end
            local id = saved

            local snapshot = { name = fields.name, short = fields.short, type = fields.type, colour = fields.colour or '#1971c2', logo = fields.logo or nil, requireDuty = fields.requireDuty ~= false, administrator = first }
            mdt.audit.log(a, { action = 'management.department.create', record = { type = 'department', id = id }, details = snapshot })
            mdt.revisions.save(a, 'department', id, snapshot, { summary = 'Created' })

            return committed(a, data, { id = id }, { department = id })
        end)
    end

    local function updateDepartment(a, data, id, fields)
        return locked(function()
            if not may(a, 'departments.manage', id) then return nil, 'no_permission' end

            local dept = directory.get(id)
            if not dept then return nil, 'not_found' end
            if fields.type and fields.type ~= dept.type then
                if not a.superadmin then return nil, 'no_permission' end
                if dept.type == 'police' then
                    for _, row in ipairs(payOverrides()) do
                        if row.department_id == id then return nil, 'pay_overrides' end
                    end
                end
                -- Do not strand staff or applicants. An older misconfiguration can still be
                -- corrected when the forms belong to the type we are restoring.
                if installedTables({ 'blue_mdt_application_forms' }).blue_mdt_application_forms
                    and MySQL.scalar.await('SELECT 1 FROM blue_mdt_application_forms WHERE department_id = ? AND department_type = ? LIMIT 1',
                        { id, dept.type }) then return nil, 'department_has_forms' end
            end
            if fields.short and shortTaken(fields.short, id) then return nil, 'short_taken' end

            local before = { name = dept.name, short = dept.short, type = dept.type, colour = dept.colour, logo = dept.logo, requireDuty = dept.requireDuty }
            local after = {
                name = fields.name or dept.name,
                short = fields.short or dept.short,
                type = fields.type or dept.type,
                colour = fields.colour or dept.colour,
                requireDuty = fields.requireDuty == nil and dept.requireDuty or fields.requireDuty,
            }
            if fields.logo == nil then after.logo = dept.logo elseif fields.logo then after.logo = fields.logo end

            local changes = mdt.audit.diff(before, after)
            if not changes then return true end

            local saved, failure = writing(a, function()
                local ok, err = pcall(MySQL.update.await, "UPDATE blue_mdt_departments SET name = ?, short = ?, type = ?, colour = ?, logo = NULLIF(?, ''), require_duty = ? WHERE id = ?", {
                    after.name, after.short, after.type, after.colour, after.logo or '', after.requireDuty and 1 or 0, id,
                })
                if not ok then
                    if tostring(err):find('Duplicate entry', 1, true) then return nil, 'short_taken' end
                    error(err, 0)
                end
                if err == 0 then return nil, 'not_found' end
                admin.departments.committed()
                if not publish({ 'departments' }) then return nil, 'reload_failed' end
                return true
            end)
            if not saved then return nil, failure end

            mdt.audit.log(a, { action = 'management.department.edit', record = { type = 'department', id = id }, details = changes })
            mdt.revisions.save(a, 'department', id, after, { summary = 'Details changed' })

            return committed(a, data, true, { department = id })
        end)
    end

    mdt.callback('management.department.save', { perm = 'management.view' }, function(a, data)
        local id
        if data.id ~= nil then
            id = validate.int(data.id, 1)
            if not id then return nil, 'bad_request' end
        end

        local fields, err = departmentFields(data)
        if not fields then return nil, err end

        if id then return updateDepartment(a, data, id, fields) end
        return createDepartment(a, data, fields)
    end)

    -- Optional modules can be switched off after storing data. Look for the actual tables,
    -- even when no module registered this boot. Only these fixed queries can run.
    local ownership = {
        blue_mdt_application_forms = 'SELECT 1 FROM blue_mdt_application_forms WHERE department_id = ? LIMIT 1',
        blue_mdt_bulletins_notices = 'SELECT 1 FROM blue_mdt_bulletins_notices WHERE department_id = ? LIMIT 1',
        blue_mdt_evidence_lockers = 'SELECT 1 FROM blue_mdt_evidence_lockers WHERE department_id = ? LIMIT 1',
        blue_mdt_pd_events = 'SELECT 1 FROM blue_mdt_pd_events WHERE department_id = ? LIMIT 1',
        blue_mdt_pd_pay = 'SELECT 1 FROM blue_mdt_pd_pay WHERE department_id = ? AND enabled = 1 LIMIT 1',
    }

    local function ownsData(id)
        if MySQL.scalar.await('SELECT COUNT(*) FROM blue_mdt_records WHERE department_id = ?', { id }) > 0 then return true end
        for name in pairs(installedTables(keys(ownership))) do
            local check = ownership[name]
            if check and MySQL.scalar.await(check, { id }) then return true end
        end
        return false
    end

    mdt.callback('management.department.delete', { perm = 'management.view' }, function(a, data)
        local id = validate.int(data.id, 1)
        if not id then return nil, 'bad_request' end
        if not a.superadmin then return nil, 'no_permission' end

        return locked(function()
            local dept = directory.get(id)
            if not dept then return nil, 'not_found' end

            if ownsData(id) then return nil, 'department_in_use' end
            if not model.same(shape(directory.get(id)), shape(dept)) then return nil, 'stale' end

            local statements = {}
            for _, role in ipairs(dept.roles) do
                for _, tableName in ipairs({ 'blue_mdt_role_grades', 'blue_mdt_role_permissions', 'blue_mdt_role_members' }) do
                    statements[#statements + 1] = { query = 'DELETE FROM ' .. tableName .. ' WHERE role_id = ?', values = { role.id } }
                end
            end
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_roles WHERE department_id = ?', values = { id } }
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_department_jobs WHERE department_id = ?', values = { id } }
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_sharing WHERE owner_id = ? OR viewer_id = ?', values = { id, id } }
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_departments WHERE id = ?', values = { id } }

            local ok, failure = commit(a, statements, { 'departments', 'sharing' })
            if not ok then return nil, failure end

            mdt.audit.log(a, { action = 'management.department.delete', record = { type = 'department', id = id }, details = { name = dept.name, short = dept.short } })

            return committed(a, data, true, { department = id })
        end)
    end)

    -- An assignment survives only for continuously linked jobs. Also discard any
    -- old orphaned scope on relink. A change to the minimum grade keeps the link.
    -- Apply this to the review model and persist it in the job-map transaction.
    local function pruneScopes(after, previous, statements, details)
        local batches, removed, narrowed = {}, 0, 0
        for cid, grants in pairs(after.grants) do
            for roleId, scope in pairs(grants) do
                if scope ~= true then
                    local changed = false
                    for job in pairs(scope) do
                        local wasLinked, nowLinked = previous[job] ~= nil, after.jobs[job] ~= nil
                        if wasLinked ~= nowLinked then
                            scope[job], changed = nil, true
                        end
                    end
                    if changed then
                        local encoded = ''
                        if next(scope) then
                            encoded = assert(json.encode(keys(scope)))
                            narrowed = narrowed + 1
                        else
                            grants[roleId] = nil
                            removed = removed + 1
                        end
                        -- Batch people with the same role and remaining scope.
                        local key = roleId .. ':' .. encoded
                        local batch = batches[key] or { role = roleId, scope = encoded, people = {} }
                        batches[key] = batch
                        batch.people[#batch.people + 1] = cid
                    end
                end
            end
        end
        if not next(batches) then return end
        details.assignments = { removed = removed, narrowed = narrowed }
        for _, key in ipairs(keys(batches)) do
            local batch = batches[key]
            for i = 1, #batch.people, CHUNK do
                local people = { table.unpack(batch.people, i, math.min(i + CHUNK - 1, #batch.people)) }
                if batch.scope == '' then
                    statements[#statements + 1] = {
                        query = 'DELETE FROM blue_mdt_role_members WHERE role_id = ? AND citizenid IN (?) AND job_scope IS NOT NULL',
                        values = { batch.role, people },
                    }
                else
                    statements[#statements + 1] = {
                        query = 'UPDATE blue_mdt_role_members SET job_scope = ? WHERE role_id = ? AND citizenid IN (?) AND job_scope IS NOT NULL',
                        values = { batch.scope, batch.role, people },
                    }
                end
            end
        end
    end

    mdt.callback('management.department.jobs', { perm = 'management.view' }, function(a, data)
        local id = validate.int(data.id, 1)
        if not id or type(data.jobs) ~= 'table' or #data.jobs > 16 then return nil, 'bad_request' end

        local wanted = {}
        for i = 1, #data.jobs do
            local entry = data.jobs[i]
            local job = type(entry) == 'table' and validJob(entry.job)
            local minGrade = type(entry) == 'table' and validate.int(entry.minGrade or 0, 0, 255)
            if not job or not minGrade then return nil, 'bad_request' end
            wanted[job] = minGrade
        end

        local known = {}
        for _, job in ipairs(qbxJobs()) do known[job.name] = true end

        return change(a, data, id, 'departments.jobs', function(after, dept)
            for job in pairs(wanted) do
                if next(known) and not known[job] then return nil, 'unknown_job' end
                -- Every civilian has the unemployed job: mapping it would make the whole server members. Super-admins only.
                if job == 'unemployed' and not dept.jobs[job] and not a.superadmin then return nil, 'no_permission' end
                -- Taking another department's job would make its staff members here: super-admins only.
                if not dept.jobs[job] and not a.superadmin then
                    for otherId, other in pairs(directory.all()) do
                        if otherId ~= id and other.jobs[job] then return nil, 'job_taken' end
                    end
                end
            end

            local changes = mdt.audit.diff({ jobs = dept.jobs }, { jobs = wanted })
            if not changes then return { statements = {}, action = 'management.department.jobs', summary = 'Jobs unchanged' } end

            -- This runs under the same management lock as pd.pay and restore.
            -- A second mapping makes a job shared even if its minimum is high.
            for _, row in ipairs(payOverrides()) do
                local before, minimum = dept.jobs[row.job], wanted[row.job]
                if row.department_id == id then
                    if before and (not minimum or (minimum > before and minimum > row.grade_level)) then
                        return nil, 'pay_overrides'
                    end
                elseif not before and minimum then
                    return nil, 'pay_overrides'
                end
            end

            after.jobs = wanted
            local statements = { { query = 'DELETE FROM blue_mdt_department_jobs WHERE department_id = ?', values = { id } } }
            for _, job in ipairs(keys(wanted)) do
                statements[#statements + 1] = { query = 'INSERT INTO blue_mdt_department_jobs (department_id, job, min_grade) VALUES (?, ?, ?)', values = { id, job, wanted[job] } }
            end
            if after.roleBased then pruneScopes(after, dept.jobs, statements, changes) end

            return { statements = statements, action = 'management.department.jobs', summary = 'Jobs changed', details = changes }
        end)
    end)
end
