return function(shared)
    local mdt = shared.mdt
    local admin = shared.admin
    local validate = shared.validate
    local directory = shared.directory
    local contains = shared.contains
    local keys = shared.keys
    local may = shared.may
    local viewable = shared.viewable
    local reviewer = shared.reviewer
    local change = shared.change

    -- ── Permission matrix ────────────────────────────────────────────────────────────────────────────────

    -- The largest edit one save carries: every cell of 200 permissions by 20 roles.
    local MATRIX_CELLS <const> = 4000
    local MATRIX_PERMS <const> = 512
    local MATRIX_BYTES <const> = 112 * 1024
    -- A change to a role, assignment or the Everyone baseline can invalidate a preview.
    local revision = 0
    admin.departments.onChange(function() revision = revision + 1 end)
    local function categoryManager(a, id)
        local m = a.memberships[id]
        return a.superadmin or (m and m.active and m.admin and may(a, 'permissions.manage', id, true)) == true
    end

    mdt.callback('management.matrix', { read = true, perm = 'management.view' }, function(a, data)
        local deptId = validate.int(data.department, 1)
        if not deptId then return nil, 'bad_request' end
        if not contains(viewable(a), deptId) then return nil, 'no_permission' end

        local dept = directory.get(deptId)
        if not dept then return nil, 'not_found' end

        local who = reviewer(a, deptId, {})
        local canEdit = may(a, 'permissions.manage', deptId, true)

        local perms, held = {}, {}
        for _, perm in ipairs(mdt.permissionList()) do
            perms[#perms + 1] = { name = perm.name, label = perm.label, description = perm.description, category = perm.category, module = perm.module }
            held[perm.name] = a.superadmin or who.holds(perm.name)
        end

        local roles = {}
        for _, role in ipairs(dept.roles) do
            roles[#roles + 1] = {
                id = role.id, name = role.name, rank = role.rank, colour = role.colour, admin = role.admin,
                defaultRole = role.defaultRole == true, own = role.own, effective = role.effective,
                editable = canEdit and (a.superadmin or role.rank < who.rank),
            }
        end

        return {
            department = { id = dept.id, name = dept.name, short = dept.short, colour = dept.colour,
                type = dept.type, roleBased = dept.roleBased == true },
            roleBased = dept.roleBased == true,
            revision = revision,
            everyone = dept.everyone or {}, categories = dept.categories or {},
            canEditCategories = categoryManager(a, deptId),
            permissions = perms, roles = roles, held = held, canEdit = canEdit,
            rank = who.rank, superadmin = a.superadmin, limit = MATRIX_CELLS,
        }
    end)

    -- Everyone is a baseline for active staff. Only an ACE administrator can
    -- change it. Individual denials always win over these optional grants.
    -- Category changes restrict all roles at once, so only administrators of
    -- the department can make them. Store a single category per transaction.
    mdt.callback('management.rules.save', { perm = 'management.view', maxBytes = MATRIX_BYTES }, function(a, data)
        local deptId = validate.int(data.department, 1)
        if not deptId or type(data.revision) ~= 'number' then return nil, 'bad_request' end
        return change(a, data, deptId, 'permissions.manage', function(_, dept)
            if data.revision ~= revision then return nil, 'stale' end
            local key, value, details, action, summary
            if data.scope == 'everyone' then
                if not a.superadmin then return nil, 'no_permission' end
                if type(data.changes) ~= 'table' then return nil, 'bad_request' end
                value, details = {}, { changes = {} }
                for name in pairs(dept.everyone or {}) do value[name] = true end
                for name, grant in pairs(data.changes) do
                    if type(name) ~= 'string' or not admin.permissions.exists(name) or type(grant) ~= 'boolean' then
                        return nil, 'bad_request'
                    end
                    if grant ~= (value[name] == true) then
                        details.changes[#details.changes + 1] = { permission = name, grant = grant }
                        value[name] = grant or nil
                    end
                end
                if #details.changes == 0 then return { statements = {} } end
                key, action, summary = 'access:everyone', 'management.everyone', 'Changed the Everyone baseline'
            elseif data.scope == 'category' then
                if not categoryManager(a, deptId) then return nil, 'no_permission' end
                local kind, name = data.kind, data.category
                local module = admin.categories.module(kind, name)
                if not module or not mdt.loaded(module) then return nil, 'bad_request' end
                local roles = {}
                for _, role in ipairs(dept.roles) do if not role.admin then roles[role.id] = true end end
                if not admin.categories.valid(data.rule, roles) then return nil, 'bad_request' end
                local before = ((dept.categories or {})[kind] or {})[name]
                key = ('access:%d:%s:%s'):format(deptId, kind, name)
                -- Editors submit only non-administrator fields. Preserve any previous
                -- exception while a role is an administrator, including on a default reset.
                value = shared.model.clone(data.rule)
                for _, role in ipairs(dept.roles) do
                    local id = 'r' .. role.id
                    if role.admin and before then value.roles[id] = before.roles[id] end
                end
                details = { kind = kind, category = name, before = before, after = value }
                action, summary = 'management.category', 'Changed ' .. kind .. ' access for ' .. name
            else
                return nil, 'bad_request'
            end
            local reset = data.scope == 'everyone' and not next(value)
                or data.scope == 'category' and value.default == 'edit' and not next(value.roles)
            local statement = { query = 'DELETE FROM blue_mdt_meta WHERE `key` = ?', values = { key } }
            if not reset then
                local encoded = json.encode(value)
                if #encoded > 60000 then return nil, 'too_large' end
                statement = { query = 'INSERT INTO blue_mdt_meta (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)',
                    values = { key, encoded } }
            end
            return { statements = { statement }, details = details, summary = summary, action = action, result = true }
        end)
    end)

    -- Compact cells: { perm index (1-based into `perms`), role id, effect } with 0 inherit, 1 grant, 2 deny.
    local CELL_EFFECTS <const> = { [0] = 'inherit', [1] = true, [2] = false }

    mdt.callback('management.matrix.save', { perm = 'management.view', maxBytes = MATRIX_BYTES }, function(a, data)
        local deptId = validate.int(data.department, 1)
        if not deptId or type(data.perms) ~= 'table' or type(data.changes) ~= 'table' or #data.changes == 0 then return nil, 'bad_request' end
        if #data.changes > MATRIX_CELLS or #data.perms > MATRIX_PERMS then return nil, 'too_large' end

        local perms = {}
        for i = 1, #data.perms do
            local perm = data.perms[i]
            if type(perm) ~= 'string' or not admin.permissions.exists(perm) then return nil, 'bad_request' end
            perms[i] = perm
        end

        local wanted, seen = {}, {}
        for i = 1, #data.changes do
            local entry = data.changes[i]
            if type(entry) ~= 'table' then return nil, 'bad_request' end
            local perm = perms[validate.int(entry[1], 1, #perms) or 0]
            local roleId = validate.int(entry[2], 1)
            local code = validate.int(entry[3], 0, 2)
            if not perm or not roleId or not code then return nil, 'bad_request' end
            local key = roleId .. '|' .. perm
            if seen[key] then return nil, 'bad_request' end
            seen[key] = true
            wanted[#wanted + 1] = { role = roleId, permission = perm, effect = CELL_EFFECTS[code] }
        end

        return change(a, data, deptId, 'permissions.manage', function(after)
            if data.revision ~= nil and data.revision ~= revision then return nil, 'stale' end
            local details, byRole = {}, {}
            local function label(v) return v == nil and 'inherit' or (v and 'grant' or 'deny') end

            for _, w in ipairs(wanted) do
                local role = after.roles[w.role]
                if not role then return nil, 'not_found' end

                local old = role.own[w.permission]
                -- true grants, false denies, nil inherits (`x and false or nil` would turn a deny into inherit).
                local new
                if w.effect ~= 'inherit' then new = w.effect end

                if old ~= new then
                    role.own[w.permission] = new
                    local entry = byRole[w.role] or { cleared = {}, set = {} }
                    byRole[w.role] = entry
                    entry.cleared[#entry.cleared + 1] = w.permission
                    if new ~= nil then entry.set[#entry.set + 1] = { w.permission, new and 1 or 0 } end
                    details[#details + 1] = { role = w.role, roleName = role.name, permission = w.permission, from = label(old), to = label(new) }
                end
            end

            -- One delete and batched inserts per role, all in the same transaction.
            local statements = {}
            for _, roleId in ipairs(keys(byRole)) do
                local entry = byRole[roleId]
                statements[#statements + 1] = { query = 'DELETE FROM blue_mdt_role_permissions WHERE role_id = ? AND permission IN (?)', values = { roleId, entry.cleared } }
                for i = 1, #entry.set, 200 do
                    local tuples, values = {}, {}
                    for j = i, math.min(#entry.set, i + 199) do
                        tuples[#tuples + 1] = '(?, ?, ?)'
                        values[#values + 1] = roleId
                        values[#values + 1] = entry.set[j][1]
                        values[#values + 1] = entry.set[j][2]
                    end
                    statements[#statements + 1] = { query = 'INSERT INTO blue_mdt_role_permissions (role_id, permission, effect) VALUES ' .. table.concat(tuples, ', '), values = values }
                end
            end

            return { statements = statements, action = 'management.permissions', summary = ('%d permission change(s)'):format(#details), details = { changes = details }, result = { changed = #details } }
        end)
    end)
end
