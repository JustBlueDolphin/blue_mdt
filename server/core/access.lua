-- can(): the one access check. Every callback, record view and document edit goes through it.
--
--   can(src, 'reports.edit')                       -- holds the permission in an active department
--   can(src, 'reports.view', { type = 'report', id = 12 })  -- ...and may see that record
--
-- Record rules: explicit denies win for everyone except super-admins. Sharing, ACL people/roles and
-- listed departments grant read reach only. Mutations, access and sealing use the owning department's
-- grants. Restricted/sealed visibility and tag ACLs further limit reach; guarded views are audited.
local actor = require 'server.core.actor'
local departments = require 'server.core.departments'
local records = require 'server.core.records'
local sharing = require 'server.core.sharing'
local tags = require 'server.core.tags'
local audit = require 'server.core.audit'

local access = {}
local viewed = {}
-- Dedup entries expire after a second and are bounded at 4000; unrelated policy changes preserve them.

function access.isSteward(recordType, deptId)
    local def, dept = records.type(recordType), departments.get(deptId)
    for _, kind in ipairs(def and def.stewards or {}) do if dept and dept.type == kind then return true end end
    return false
end

---Holds the permission in a department of one of these types. The boss of every department holds every right in it,
---so a right that reaches a citizen or another department (a ruling, a law, a seizure) asks this as well.
---@param a MdtActor
---@param perm string
---@param types table<string, true>
---@return boolean
function access.heldBy(a, perm, types)
    if a.superadmin then return true end
    for _, id in ipairs(actor.granting(a, perm)) do
        local dept = departments.get(id)
        if dept and types[dept.type] then return true end
    end
    return false
end

local READ <const> = { view = true, list = true, search = true, read = true }

---@param list any[]?
---@param value any
---@return boolean
local function contains(list, value)
    if not list then return false end

    for i = 1, #list do
        if list[i] == value then return true end
    end

    return false
end

---@param subject integer|MdtActor
---@return MdtActor?
local function resolve(subject)
    if type(subject) == 'table' then return actor.current(subject) and subject or nil end

    return actor.get(subject)
end

access.actor = resolve

---@param a MdtActor
---@param perm string
---@param env MdtEnvelope
---@return integer[] departments granting perm that reach the record
local function reaching(a, perm, env)
    local out = {}
    local listed = env.acl.departments
    local read = READ[perm:match('%.([^%.]+)$')] == true
    local named = contains(env.acl.people, a.citizenid)
    local heldRoles = actor.roles(a)
    local roleGrant = false
    for _, id in ipairs(env.acl.roles or {}) do if heldRoles[id] then roleGrant = true end end

    for _, deptId in ipairs(actor.granting(a, perm)) do
        if (not env.department and (read or access.isSteward(env.type, deptId))) or env.department == deptId or (read and sharing.allows(env.type, env.department, deptId)) or (read and (contains(listed, deptId) or named or roleGrant)) then
            out[#out + 1] = deptId
        end
    end

    return out
end

-- Legacy thresholds on records and tags keep the ranks of the roles held at
-- their pre-conversion values. A new role carries no positive legacy rank.
-- The same value must be bound in list/count queries and used on direct reads.
local function aclRank(deptId, membership)
    local dept = departments.get(deptId)
    if not dept then return 0 end
    if not dept.roleBased then return membership.rank end

    local highest = 0
    for id in pairs(membership.roles) do
        local role = departments.role(id)
        if role and role.department == deptId and role.legacyRank then
            highest = math.max(highest, role.legacyRank)
        end
    end
    return highest
end

---Whether the actor matches an ACL's roles or one of its department grants.
---@param a MdtActor
---@param acl MdtAcl
---@param owner integer?
---@param reach integer[]
---@return boolean
local function matchAcl(a, acl, owner, reach)
    if contains(acl.people, a.citizenid) then return true end

    if acl.roles then
        local held = actor.roles(a)

        for i = 1, #acl.roles do
            if held[acl.roles[i]] then return true end
        end
    end

    local listed = acl.departments

    if not listed and (acl.minRank or (not acl.roles and not acl.people)) then listed = owner and { owner } or nil end
    if not listed then return false end

    for i = 1, #listed do
        local deptId = listed[i]
        local m = a.memberships[deptId]

        if m and m.active and contains(reach, deptId) and (not acl.minRank or aclRank(deptId, m) >= acl.minRank) then return true end
    end

    return false
end

---@param a MdtActor
---@param perm string
---@param env MdtEnvelope
---@param read boolean
---@return boolean
local function check(a, perm, env, read)
    local def = records.type(env.type)
    if not def or actor.denied(a, perm) then return false end
    if not require('server.core.categories').permits(a, env.type, env.department, env.category, read) then return false end

    local acl = env.acl
    local named = contains(acl.people, a.citizenid)
    local author = env.author ~= nil and env.author == a.citizenid
    local reach = reaching(a, perm, env)

    if #reach == 0 and not ((named or author) and read) then return false end

    local sealHolder = #reaching(a, def.permission .. '.seal', env) > 0

    if env.visibility == 'sealed' then
        if not (named and read) and not sealHolder then return false end
    elseif env.visibility == 'restricted' then
        if not named and not author and not sealHolder and not matchAcl(a, acl, env.department, reach) then return false end
    end

    if not sealHolder then
        for _, tagId in ipairs(env.tags) do
            local tag = tags.get(tagId)

            if tag and tag.acl and not contains(tag.acl.people, a.citizenid) and not matchAcl(a, tag.acl, env.department, reach) then
                return false
            end
        end
    end

    return true
end

-- Audience estimates only. Apply live reach, visibility and tag rules without
-- registering a watcher or authorising a player session.
function access.permitsSnapshot(snapshot, perm, env)
    if snapshot.source or snapshot.superadmin or not env or not departments.settled() then return false end
    local read = READ[perm:match('%.([^%.]+)$')] == true
    return #actor.granting(snapshot, perm) > 0 and check(snapshot, perm, env, read)
end

---@param env MdtEnvelope
---@return boolean
local function guarded(env)
    if env.visibility == 'restricted' or env.visibility == 'sealed' then return true end

    for _, tagId in ipairs(env.tags) do
        local tag = tags.get(tagId)
        if tag and tag.acl then return true end
    end

    return false
end

---Whether a record needs more than department membership to read: restricted, sealed, or a tag with an ACL.
access.guarded = guarded

---@class MdtCanOptions
---@field silent boolean? don't audit this check (use when filtering lists)

---@param subject integer|MdtActor a player source or an actor
---@param perm string `resource.action`
---@param record { type: string, id: string|integer }|MdtEnvelope|nil
---@param options MdtCanOptions?
---@return boolean allowed
---@return string? reason 'no_access' | 'no_permission' | 'not_found' | 'restricted'
function access.can(subject, perm, record, options)
    local open = departments.settled()
    local a = resolve(subject)
    if not a then return false, 'no_access' end
    if not open and not a.superadmin then return false, 'policy_unavailable' end
    if not a.superadmin and not require('server.core.permissions').exists(perm) then return false, 'no_permission' end

    local action = perm:match('%.([^%.]+)$')
    local read = READ[action] == true
    local silent = options and options.silent

    if not record then
        local ok = a.superadmin or #actor.granting(a, perm) > 0

        if not read and not silent then audit.log(a, { action = 'permission.check', permission = perm, result = ok }) end

        return ok, not ok and 'no_permission' or nil
    end

    local env, err
    if records.isEnvelope(record) then env = record else env, err = records.envelope(record.type, record.id) end
    if not env then return false, err or 'not_found' end

    local ok = a.superadmin or check(a, perm, env, read)
    -- The envelope read and check can await: a policy change landing meanwhile replaced this actor, so its
    -- grants are old. Never decide on them (callers treat `stale` as uncertain, never as allowed).
    if not departments.settled() and not a.superadmin then return false, 'policy_unavailable' end
    if a.source and not actor.current(a) then return false, 'stale' end
    if ok and read and not (options and options.nowatch) then require('server.core.api').watchRecord(a.source, env.type, env.id) end

    if not silent then
        if read and guarded(env) then
            -- Keyed by character and session generation, so source reuse or a character switch is never hidden.
            local k = table.concat({ a.citizenid, a.generation or 0, perm, env.type, env.id, tostring(ok) }, '\0')
            local now = GetGameTimer()
            if viewed[k] and now - viewed[k] < 1000 then return ok, not ok and 'restricted' or nil end
            if not viewed[k] then
                viewed.count = (viewed.count or 0) + 1
                if viewed.count > 4000 then viewed = { count = 1 } end
            end
            viewed[k] = now
            audit.log(a, { action = 'record.view', permission = perm, result = ok, record = env, details = { visibility = env.visibility } })
        elseif not read then
            audit.log(a, { action = 'permission.check', permission = perm, result = ok, record = env })
        end
    end

    if ok then return true end

    return false, guarded(env) and 'restricted' or 'no_permission'
end

---Keeps visible rows; guarded rows actually returned are audited.
---@generic T
---@param subject integer|MdtActor
---@param perm string
---@param recordType string
---@param rows T[]
---@param idField string? defaults to 'id'
---@return T[]
function access.filter(subject, perm, recordType, rows, idField)
    departments.settled()
    local a = resolve(subject)
    if not a then return {} end

    idField = idField or 'id'

    local ids = {}
    for i = 1, #rows do ids[i] = rows[i][idField] end

    local envelopes = records.envelopes(recordType, ids)
    local out = {}

    for i = 1, #rows do
        local env = envelopes[tostring(rows[i][idField])]
        if env and access.can(a, perm, env) then out[#out + 1] = rows[i] end
    end

    return out
end

---An exact WHERE policy for paginated SQL, including rank and tag ACLs. Join the existing record
---envelope as `alias`; use the SAME predicate for rows and counts. Custom types must project their
---default envelope into SQL (see roster). Audit guarded rows actually returned via can/filter.
---@param subject integer|MdtActor
---@param perm string
---@param recordType string
---@param alias string? defaults to 'r'
---@return string clause
---@return any[] params
function access.sqlFilter(subject, perm, recordType, alias)
    local open = departments.settled()
    local a = resolve(subject)
    if not a then return '1 = 0', {} end
    if a.superadmin then return '1 = 1', {} end
    if not open then return '1 = 0', {} end
    if actor.denied(a, perm) then return '1 = 0', {} end
    alias = alias or 'r'
    assert(alias:match('^[%w_]+$'), 'bad SQL alias')
    local def = records.type(recordType)
    if not def then return '1 = 0', {} end
    local params = {}
    local function bind(v) params[#params + 1] = v; return '?' end
    local function has(acl, field, value)
        return ('JSON_CONTAINS(COALESCE(JSON_EXTRACT(%s, "$.%s"), "[]"), %s)'):format(acl, field, bind(json.encode(value)))
    end
    local acl = alias .. '.acl'
    local read = READ[perm:match('%.([^%.]+)$')] == true
    local held = actor.roles(a)
    local viewers = actor.granting(a, perm)
    local function named() return has(acl, 'people', a.citizenid) end
    local function sealedNamed() return read and named() or '0' end
    local function author() return alias .. '.author = ' .. bind(a.citizenid) end
    local function departmentReach(deptId, sharingRead)
        local owners = sharingRead and sharing.ownersVisibleTo(recordType, { deptId }) or { deptId }
        local parts = {}
        if sharingRead or access.isSteward(recordType, deptId) then parts[1] = alias .. '.department_id IS NULL' end
        for _, owner in ipairs(owners) do parts[#parts + 1] = alias .. '.department_id = ' .. bind(owner) end
        if sharingRead then
            parts[#parts + 1] = has(acl, 'departments', deptId)
            parts[#parts + 1] = named()
            for roleId in pairs(held) do parts[#parts + 1] = has(acl, 'roles', roleId) end
        end
        return '(' .. table.concat(parts, ' OR ') .. ')'
    end
    local function aclMatch(expression, isTag)
        local parts = { has(expression, 'people', a.citizenid) }
        for roleId in pairs(held) do parts[#parts + 1] = has(expression, 'roles', roleId) end
        for _, deptId in ipairs(viewers) do
            local m = a.memberships[deptId]
            local listed = has(expression, 'departments', deptId)
            local fallback = (' OR (JSON_EXTRACT(%s, "$.departments") IS NULL AND (JSON_EXTRACT(%s, "$.minRank") IS NOT NULL OR (JSON_EXTRACT(%s, "$.roles") IS NULL AND JSON_EXTRACT(%s, "$.people") IS NULL)) AND %s.department_id = %s)'):format(expression, expression, expression, expression, alias, bind(deptId))
            local match = ('((%s%s) AND COALESCE(JSON_VALUE(%s, "$.minRank"), 0) <= %s)'):format(listed, fallback, expression, bind(aclRank(deptId, m)))
            -- Only a record's own ACL extends read reach. A tag must match a
            -- department that reaches this record. Bind after the threshold.
            if isTag or not read then match = match .. ' AND ' .. departmentReach(deptId, read) end
            parts[#parts + 1] = match
        end
        return '(' .. table.concat(parts, ' OR ') .. ')'
    end
    local function reaches(permission, sharingRead)
        local out = {}
        for _, deptId in ipairs(actor.granting(a, permission)) do
            out[#out + 1] = departmentReach(deptId, sharingRead)
        end
        return #out > 0 and '(' .. table.concat(out, ' OR ') .. ')' or '0'
    end
    local sealer = def.permission .. '.seal'
    local clause = '(' .. reaches(perm, read)
    if read then clause = clause .. ' OR ' .. named() .. ' OR ' .. author() end
    clause = clause .. ') AND (' .. alias .. ".visibility IN ('internal', 'public') OR (" .. alias .. ".visibility = 'sealed' AND (" .. sealedNamed() .. ' OR ' .. reaches(sealer, false) .. ')) OR (' .. alias .. ".visibility = 'restricted' AND (" .. named() .. ' OR ' .. author() .. ' OR ' .. reaches(sealer, false) .. ' OR ' .. aclMatch(acl, false) .. ')))'
    -- On ownerless records the implicit owner comparison can be SQL NULL.
    -- Only a positive match satisfies a restrictive tag.
    clause = clause .. ' AND (' .. reaches(sealer, false) .. ' OR NOT EXISTS (SELECT 1 FROM blue_mdt_record_tags rt JOIN blue_mdt_tags tag ON tag.id = rt.tag_id WHERE rt.record_type = ' .. bind(recordType) .. ' AND rt.record_id = ' .. alias .. '.record_id AND tag.acl IS NOT NULL AND NOT COALESCE(' .. aclMatch('tag.acl', true) .. ', 0)))'
    clause = clause .. require('server.core.categories').filter(a, recordType, alias, read, bind)
    return '(' .. clause .. ')', params
end

-- A type can withhold records in a workflow state such as a court draft.
-- Use the same batch predicate for publication, public links and direct reads.
local function publishable(def, id)
    if not def.publishable then return true end
    id = tostring(id)
    return def.publishable({ id })[id] == true
end

---Whether a record may be shown to anyone, including players outside the MDT.
---@param recordType string
---@param id string|integer
---@return boolean
function access.isPublic(recordType, id)
    return access.publicIds(recordType, { id })[tostring(id)] == true
end

---The ids in `ids` that are public. One batch.
---@param recordType string
---@param ids (string|integer)[]
---@return table<string, true>
function access.publicIds(recordType, ids)
    local def = records.type(recordType)
    if not def or #ids == 0 then return {} end
    local out, eligible = {}, def.publishable and def.publishable(ids)

    for id, env in pairs(records.envelopes(recordType, ids)) do
        if (not def.publishable or eligible[id] == true) and env.visibility == 'public' and not guarded(env)
            and require('server.core.categories').permits(nil, env.type, env.department, env.category, true) then out[id] = true end
    end

    return out
end

---What may the actor do with this record's access settings? For the AccessEditor.
---@param subject integer|MdtActor
---@param recordType string
---@param id string
---@return { canEdit: boolean, canSeal: boolean, canPublish: boolean }
function access.accessRights(subject, recordType, id)
    departments.settled()
    local def = records.type(recordType)
    if not def then return { canEdit = false, canSeal = false, canPublish = false } end

    local target = { type = recordType, id = id }
    local opts = { silent = true }
    local publishPerm = def.permission .. '.publish'
    -- Do the workflow read before evaluating permissions. setAccess also holds the record lock.
    local available = publishable(def, id)

    return {
        canEdit = access.can(subject, def.permission .. '.access', target, opts),
        canSeal = access.can(subject, def.permission .. '.seal', target, opts),
        canPublish = available and access.can(subject, publishPerm, target, opts),
    }
end

local function legacyDepartments(owner, listed)
    local ids = listed or { owner }
    if #ids == 0 then return false end
    for _, id in ipairs(ids) do
        local dept = departments.get(id)
        if not dept or dept.roleBased then return false end
    end
    return true
end

local function sameDepartments(left, right)
    if #(left or {}) ~= #(right or {}) then return false end
    for _, id in ipairs(left or {}) do if not contains(right, id) then return false end end
    return true
end

-- Custom records can include live defaults that this editor cannot remove.
-- Dropping the threshold would open those department grants.
local function canReplaceMinRank(env)
    return env.acl.minRank ~= nil and records.accessAcl(env, nil).minRank == env.acl.minRank
        and sameDepartments(env.acl.departments, records.accessAcl(env, env.acl).departments)
end

-- A missing field on an older client must never drop a threshold or add a
-- department to it. Replacing it explicitly requires a valid named audience.
local function editedAcl(env, input)
    if input ~= nil and type(input) ~= 'table' then return nil end
    local acl = records.accessAcl(env, input)
    -- A role or department can disappear while the panel is open. An empty
    -- list after validation must not silently select the whole owner instead.
    local selected = input or env.acl
    for _, key in ipairs({ 'departments', 'roles', 'people' }) do
        local ids = selected[key]
        if ids ~= nil and type(ids) ~= 'table' then return nil end
        if ids and #ids > 0 and not acl[key] and not records.cleanAcl(selected)[key] then return nil end
    end
    if not input then return acl end
    local previous = env.acl
    if input.replaceMinRank ~= nil then
        if input.replaceMinRank ~= previous.minRank or input.minRank ~= nil or acl.departments or not (acl.roles or acl.people) then return nil end
        if not canReplaceMinRank(env) then return nil end
        return acl
    end
    if previous.minRank == nil and input.minRank == nil then return acl end
    if legacyDepartments(env.department, previous.departments) and legacyDepartments(env.department, acl.departments) then return acl end
    if input.minRank ~= nil and (not acl.minRank or acl.minRank ~= previous.minRank) then return nil end
    local stored = records.accessAcl(env, nil)
    if not sameDepartments(stored.departments, acl.departments) then return nil end
    acl.minRank = stored.minRank
    return acl
end

---Changes access with '<resource>.access'; '.seal' for every sealed ACL change, '.publish' to make public.
---@param subject integer|MdtActor
---@param recordType string
---@param id string
---@param input { visibility: string?, acl: table? }
---@return boolean ok
---@return string? error
local function setAccessLocked(subject, recordType, id, input)
    local a = resolve(subject)
    local def = records.type(recordType)
    if not a or not def then return false, 'not_found' end

    local env = records.envelope(recordType, id)
    if not env then return false, 'not_found' end

    local rights = access.accessRights(a, recordType, id)
    if not rights.canEdit then return false, 'no_permission' end

    local visibility = records.VISIBILITY[input.visibility] and input.visibility or env.visibility
    local acl = editedAcl(env, input.acl)
    if not acl then return false, 'bad_request' end

    if (visibility == 'sealed' or env.visibility == 'sealed') and not rights.canSeal then return false, 'no_permission' end
    if visibility == 'public' and env.visibility ~= 'public' and not rights.canPublish then return false, 'no_permission' end

    local before = { visibility = env.visibility, acl = env.acl }
    local after = { visibility = visibility, acl = acl }
    local changes = audit.diff(before, after)
    if not changes then return true end

    local queries = { { query = [[INSERT INTO blue_mdt_records (record_type, record_id, department_id, author, visibility, acl) VALUES (?, ?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE visibility = VALUES(visibility), acl = VALUES(acl)]],
        values = { recordType, id, env.department, env.author, visibility, json.encode(acl) } } }
    -- The type's own bookkeeping for an ACL change (e.g. courts' party-derived marks), in the same transaction.
    if def.onAccess then
        for _, q in ipairs(def.onAccess(tostring(id), env.acl or {}, acl) or {}) do queries[#queries + 1] = q end
    end
    if not MySQL.transaction.await(queries) then return false, 'transaction_failed' end
    require('server.core.policy').changed({ type = recordType, id = tostring(id) })
    audit.log(a, { action = 'record.access', record = env, details = changes })
    require('server.core.revisions').save(a, recordType, id, nil, { summary = ('Access: %s'):format(visibility), changes = changes })

    return true
end

function access.setAccess(subject, recordType, id, input)
    return require('server.core.serial')('record:' .. recordType .. '\0' .. tostring(id), setAccessLocked, subject, recordType, id, input)
end

---The ACL as the AccessEditor shows it: department and role names resolved.
---@param recordType string
---@param id string
---@return table?
function access.describe(recordType, id)
    local env = records.envelope(recordType, id)
    if not env then return nil end

    local dept = departments.get(env.department)

    return {
        visibility = env.visibility,
        department = dept and { id = dept.id, name = dept.name, short = dept.short, colour = dept.colour } or nil,
        canReplaceMinRank = canReplaceMinRank(env),
        author = env.author,
        acl = env.acl,
        tags = env.tags,
    }
end

return access
