return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local directory = shared.directory
    local change = shared.change
    local validJob = shared.validJob

    -- ── Roles ────────────────────────────────────────────────────────────────────────────────────────────

    local function nameTaken(m, roleName, exceptId)
        for id, role in pairs(m.roles) do
            if id ~= exceptId and role.name:lower() == roleName:lower() then return true end
        end
        return false
    end

    mdt.callback('management.role.save', { perm = 'management.view' }, function(a, data)
        local roleId = data.id ~= nil and validate.int(data.id, 1) or nil
        if data.id ~= nil and not roleId then return nil, 'bad_request' end

        local roleName = validate.text(data.name, 48)
        local rank = validate.int(data.rank, 0, 1000)
        local colour = data.colour ~= nil and data.colour ~= '' and validate.colour(data.colour) or nil
        if not roleName or not rank then return nil, 'bad_request' end
        if data.colour ~= nil and data.colour ~= '' and not colour then return nil, 'bad_colour' end
        if data.admin ~= nil and type(data.admin) ~= 'boolean' then return nil, 'bad_request' end
        if data.defaultRole ~= nil and type(data.defaultRole) ~= 'boolean' then return nil, 'bad_request' end

        local deptId
        if roleId then
            local role = directory.role(roleId)
            if not role then return nil, 'not_found' end
            deptId = role.department
        else
            deptId = validate.int(data.department, 1)
            if not deptId then return nil, 'bad_request' end
        end

        return change(a, data, deptId, 'roles.manage', function(after)
            local role = roleId and after.roles[roleId]
            if roleId and not role then return nil, 'not_found' end
            if after.roleBased and data.grades ~= nil then return nil, 'no_permission' end

            -- A rename must preserve the automatic role. Only a server administrator
            -- may change who receives a role simply by qualifying for employment.
            local wasDefault = role and role.defaultRole or false
            local defaultRole = data.defaultRole
            if defaultRole == nil then defaultRole = wasDefault end
            local isAdmin = data.admin
            if isAdmin == nil then isAdmin = role and role.admin or false end
            if defaultRole ~= wasDefault and (not after.roleBased or not a.superadmin) then return nil, 'no_permission' end
            if defaultRole then
                if isAdmin then return nil, 'bad_request' end
                for id, other in pairs(after.roles) do
                    if id ~= roleId and other.defaultRole then return nil, 'default_exists' end
                end
            end
            if nameTaken(after, roleName, roleId) then return nil, 'name_taken' end

            if role then
                local changes = mdt.audit.diff({ name = role.name, rank = role.rank, admin = role.admin, colour = role.colour, defaultRole = wasDefault },
                    { name = roleName, rank = rank, admin = isAdmin, colour = colour, defaultRole = defaultRole })
                role.name, role.rank, role.admin, role.colour, role.defaultRole = roleName, rank, isAdmin, colour, defaultRole

                return {
                    statements = { { query = "UPDATE blue_mdt_roles SET name = ?, `rank` = ?, colour = NULLIF(?, ''), is_admin = ?, is_default = ? WHERE id = ? AND department_id = ?",
                        values = { roleName, rank, colour or '', isAdmin and 1 or 0, defaultRole and 1 or 0, roleId, deptId } } },
                    action = 'management.role.edit', summary = ('Role %s changed'):format(roleName),
                    details = { role = roleId, changes = changes },
                }
            end

            after.roles[0] = { id = 0, name = roleName, rank = rank, colour = colour, admin = isAdmin, defaultRole = defaultRole, own = {}, grades = {} }

            return {
                statements = { { query = "INSERT INTO blue_mdt_roles (department_id, name, `rank`, colour, is_admin, is_default) VALUES (?, ?, ?, NULLIF(?, ''), ?, ?)",
                    values = { deptId, roleName, rank, colour or '', isAdmin and 1 or 0, defaultRole and 1 or 0 } } },
                action = 'management.role.create', summary = ('Role %s created'):format(roleName),
                details = { name = roleName, rank = rank, admin = isAdmin, defaultRole = defaultRole },
            }
        end)
    end)

    mdt.callback('management.role.delete', { perm = 'management.view' }, function(a, data)
        local roleId = validate.int(data.id, 1)
        local role = roleId and directory.role(roleId)
        if not role then return nil, roleId and 'not_found' or 'bad_request' end

        return change(a, data, role.department, 'roles.manage', function(after)
            if not after.roles[roleId] then return nil, 'not_found' end
            if after.roles[roleId].defaultRole and not a.superadmin then return nil, 'no_permission' end
            after.roles[roleId] = nil
            for _, held in pairs(after.grants) do held[roleId] = nil end

            local statements = {}
            for _, tableName in ipairs({ 'blue_mdt_role_grades', 'blue_mdt_role_permissions', 'blue_mdt_role_members' }) do
                statements[#statements + 1] = { query = 'DELETE FROM ' .. tableName .. ' WHERE role_id = ?', values = { roleId } }
            end
            statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_roles WHERE id = ? AND department_id = ?', values = { roleId, role.department } }

            return { statements = statements, action = 'management.role.delete', summary = ('Role %s deleted'):format(role.name), details = { role = roleId, name = role.name } }
        end)
    end)

    mdt.callback('management.role.grades', { perm = 'management.view' }, function(a, data)
        local roleId = validate.int(data.id, 1)
        local role = roleId and directory.role(roleId)
        if not role or type(data.grades) ~= 'table' or #data.grades > 64 then return nil, role and 'bad_request' or (roleId and 'not_found' or 'bad_request') end

        local grades, list = {}, {}
        for i = 1, #data.grades do
            local entry = data.grades[i]
            local job = type(entry) == 'table' and validJob(entry.job)
            local grade = type(entry) == 'table' and validate.int(entry.grade, 0, 255)
            if not job or not grade then return nil, 'bad_request' end
            grades[job] = grades[job] or {}
            if not grades[job][grade] then list[#list + 1] = { job, grade } end
            grades[job][grade] = true
        end

        return change(a, data, role.department, 'roles.manage', function(after, dept)
            if after.roleBased then return nil, 'no_permission' end
            local target = after.roles[roleId]
            if not target then return nil, 'not_found' end
            for job in pairs(grades) do
                if not dept.jobs[job] then return nil, 'job_not_mapped' end
            end

            local changes = mdt.audit.diff({ grades = target.grades }, { grades = grades })
            target.grades = grades

            local statements = { { query = 'DELETE FROM blue_mdt_role_grades WHERE role_id = ?', values = { roleId } } }
            for _, pair in ipairs(list) do
                statements[#statements + 1] = { query = 'INSERT INTO blue_mdt_role_grades (role_id, job, grade) VALUES (?, ?, ?)', values = { roleId, pair[1], pair[2] } }
            end

            return { statements = statements, action = 'management.role.grades', summary = ('Grades of %s changed'):format(target.name), details = { role = roleId, changes = changes } }
        end)
    end)
end
