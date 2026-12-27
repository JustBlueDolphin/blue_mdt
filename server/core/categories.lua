-- Made with AI. These rules only narrow an existing record permission. A shared
-- record follows its owning department, including for authors and named readers.
local categories = {}

local kinds = {
    report = { source = 'blue_mdt_reports', field = 'kind', module = 'records', keys = {
        incident = true, arrest = true, traffic = true, use_of_force = true, investigation = true, other = true,
    } },
    sop = { source = 'blue_mdt_bulletins_sops', field = 'category', module = 'bulletins', keys = {
        general = true, patrol = true, traffic = true, force = true, custody = true,
        investigations = true, court = true, medical = true, administration = true,
    } },
    bulletin = { source = 'blue_mdt_bulletins', field = 'category', module = 'bulletins', keys = {
        general = true, announcement = true, operations = true, training = true, event = true, recruitment = true,
    } },
}

local levels = { hidden = 0, view = 1, edit = 2 }
local byKind = {}

function categories.module(kind, key)
    local def = kinds[kind]
    if def and def.keys[key] then return def.module end
end

function categories.valid(rule, roleIds)
    if type(rule) ~= 'table' or not levels[rule.default] or type(rule.roles) ~= 'table' then return false end
    for key in pairs(rule) do if key ~= 'default' and key ~= 'roles' then return false end end
    for key, level in pairs(rule.roles) do
        local id = type(key) == 'string' and tonumber(key:match('^r([1-9]%d*)$') or '')
        if not id or (roleIds and not roleIds[id]) or not levels[level] then return false end
    end
    return true
end

-- Read into a fresh snapshot. A malformed policy stops publication instead of
-- opening its records. Deleted roles are not reused or treated as a membership.
function categories.prepare(departments)
    local nextRules, everyone = {}, {}
    local rows = assert(MySQL.query.await("SELECT `key`, `value` FROM blue_mdt_meta WHERE `key` LIKE 'access:%'"))
    for _, row in ipairs(rows) do
        if row.key == 'access:everyone' then
            local grants = json.decode(row.value)
            assert(type(grants) == 'table', 'invalid Everyone baseline')
            for name, grant in pairs(grants) do
                assert(type(name) == 'string' and grant == true, 'invalid Everyone grant')
                everyone[name] = true
            end
        else
            local id, kind, name = row.key:match('^access:(%d+):(%w+):([%w_]+)$')
            id = tonumber(id)
            local dept = departments[id]
            if dept and kinds[kind] then
                local rule = json.decode(row.value)
                assert(categories.valid(rule), 'invalid category policy')
                local active = nextRules[kind] or {}
                nextRules[kind] = active
                local rules = active[id] or {}
                active[id], rules[name] = rules, rule
                dept.categories = dept.categories or {}
                dept.categories[kind] = rules
            end
        end
    end
    for _, dept in pairs(departments) do dept.everyone = everyone end
    return nextRules
end

function categories.publish(snapshot)
    byKind = snapshot
end

-- Add one batched query on a cache miss only for record types with limits.
function categories.lookup(kind, ids)
    local result = {}
    if not byKind[kind] then return result end
    local def = kinds[kind]
    local sql = ('SELECT id, %s AS category FROM %s WHERE id IN (?)'):format(def.field, def.source)
    for _, row in ipairs(assert(MySQL.query.await(sql, { ids }))) do result[tostring(row.id)] = row.category end
    return result
end

-- Explicit role exceptions replace the default. The more restrictive of two
-- explicit exceptions wins. Staff administrators retain their recovery path.
local function allowed(a, owner, rule, read)
    local m = a and a.memberships[owner]
    local value
    if m and m.active then
        if m.admin then return true end
        for id in pairs(m.roles) do
            local level = levels[rule.roles['r' .. id]]
            if level then value = math.min(value or level, level) end
        end
    end
    return (value or levels[rule.default]) >= (read and 1 or 2)
end

function categories.permits(a, kind, owner, name, read)
    local policies = byKind[kind] and byKind[kind][owner]
    if not policies or (a and a.superadmin) then return true end
    if not name then return false end
    local rule = policies[name]
    return not rule or allowed(a, owner, rule, read)
end

-- Apply the same limits before list paging, search and totals. The alias is
-- validated by access.sqlFilter. Identifiers here come only from kinds above.
function categories.filter(a, kind, alias, read, bind)
    if not byKind[kind] then return '' end
    local def, clauses = kinds[kind], {}
    for owner, policies in pairs(byKind[kind]) do
        local denied = {}
        for name, rule in pairs(policies) do
            if not allowed(a, owner, rule, read) then denied[#denied + 1] = name end
        end
        if #denied > 0 then
            local ownerBind = bind(owner)
            local marks = {}
            for i, key in ipairs(denied) do marks[i] = bind(key) end
            clauses[#clauses + 1] = (' AND (COALESCE(%s.department_id,0) <> %s OR EXISTS (SELECT 1 FROM %s scoped_row WHERE scoped_row.id = %s.record_id AND scoped_row.%s NOT IN (%s)))')
                :format(alias, ownerBind, def.source, alias, def.field, table.concat(marks, ','))
        end
    end
    return table.concat(clauses)
end

return categories
