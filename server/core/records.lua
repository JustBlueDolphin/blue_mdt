-- Record types and their access envelopes. A record type is anything the MDT can link to, restrict or
-- reference: report, case, warrant, law, person, vehicle... Each record's envelope (owning department,
-- author, visibility, ACL, tags) is kept in blue_mdt_records unless the type supplies its own.
local validate = require 'server.core.validate'
local departments = require 'server.core.departments'

local records = {}
local copy = require 'server.core.copy'

---@alias MdtVisibility 'public'|'internal'|'restricted'|'sealed'
records.VISIBILITY = { public = true, internal = true, restricted = true, sealed = true }

---@class MdtAcl
---@field departments integer[]? may see it: members of these departments...
---@field minRank integer? ...at or above this rank there
---@field roles integer[]? holders of these roles
---@field people string[]? these citizenids, always (and the only non-holders of `<permission>.seal` who see a sealed record)

---@class MdtEnvelope
---@field type string
---@field id string
---@field department integer?
---@field author string?
---@field visibility MdtVisibility
---@field acl MdtAcl
---@field tags integer[]

---@class MdtRecordInfo
---@field title string
---@field subtitle string?

---@class MdtRecordType
---@field name string
---@field label string singular, e.g. 'Incident report'
---@field stewards string[]? department types with owner authority on ownerless records
---@field permission string the permission resource: can(src, '<permission>.view', record), '<permission>.seal'...
---@field prefix '@'|'#'|nil the editor trigger that finds it ('@' people, '#' records), nil if not referencable
---@field icon string? lucide icon name for chips and search
---@field colour string? chip colour
---@field module string?
---@field route { page: string, param: string }? the NUI page that opens one, and the param carrying its id
---@field info fun(ids: string[]): table<string, MdtRecordInfo> titles for chips, backlinks and search (batch)
---@field search (fun(actor: MdtActor, query: string, limit: integer): { id: string|integer, title: string, subtitle: string? }[])?
---@field envelope (fun(id: string): MdtEnvelope?)? supply the envelope yourself instead of blue_mdt_records
---@field publicInfo (fun(ids: string[]): table<string, MdtRecordInfo>)? titles shown on public pages (defaults to info)
---@field hideRevisions (fun(id: string): boolean)? true withholds the record's revision history (records.revisions/revision)

---@type table<string, MdtRecordType>
local types = {}
local currentModule

function records.setModule(name)
    currentModule = name
end

---Registers a record type (or updates fields of an existing one, e.g. a module adding a route to 'person').
---@param name string
---@param def table see MdtRecordType
function records.register(name, def)
    assert(type(name) == 'string' and name:match('^[%w_]+$') and #name <= 32, ('bad record type %s'):format(name))

    local existing = types[name]

    if existing then
        for k in pairs(def) do
            assert(k == 'route' or k == 'icon' or k == 'colour' or k == 'search', 'record policy is immutable: ' .. k)
        end
        for k, v in pairs(def) do existing[k] = v end
        return
    end

    assert(type(def.permission) == 'string', ('record type %s needs a permission resource'):format(name))
    assert(type(def.info) == 'function', ('record type %s needs info(ids)'):format(name))

    for _, steward in ipairs(def.stewards or {}) do assert(type(steward) == 'string' and steward:match('^[%w_]+$'), 'bad steward department type') end
    def = copy(def)
    def.name = name
    def.label = def.label or name
    def.module = def.module or currentModule
    types[name] = def
end

---@param name string
---@return MdtRecordType?
function records.type(name)
    return copy(types[name])
end

---@return table<string, MdtRecordType>
function records.types()
    return copy(types)
end

---Record types for the NUI (no functions).
---@return table[]
function records.typeList()
    local out = {}

    for name, def in pairs(types) do
        out[#out + 1] = { name = name, label = def.label, prefix = def.prefix, icon = def.icon, colour = def.colour, route = def.route, permission = def.permission }
    end

    table.sort(out, function(a, b) return a.label < b.label end)

    return out
end

---Cleans an untrusted ACL.
---@param input any
---@return MdtAcl
function records.cleanAcl(input)
    input = type(input) == 'table' and input or {}

    local acl = {
        departments = validate.list(input.departments, 32, function(v)
            local id = validate.int(v, 1)
            return departments.get(id) and id or nil
        end),
        roles = validate.list(input.roles, 64, function(v)
            local id = validate.int(v, 1)
            return departments.role(id) and id or nil
        end),
        people = validate.list(input.people, 64, validate.citizenid),
        minRank = validate.int(input.minRank, 0, 100000),
    }

    if #acl.departments == 0 then acl.departments = nil end
    if #acl.roles == 0 then acl.roles = nil end
    if #acl.people == 0 then acl.people = nil end

    return acl
end

-- Private provenance registry. Invalidating policy also invalidates previously returned envelopes.
local cache, epoch, versions = {}, 0, {}
local brands = setmetatable({}, { __mode = 'k' })
local aclSources = setmetatable({}, { __mode = 'k' })
local policy = require 'server.core.policy'
local function brand(env)
    if env then brands[env] = { epoch = epoch, version = versions[env.type .. '\0' .. env.id] or 0, snapshot = copy(env) } end
    return env
end
local function equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= 'table' then return a == b end
    for k, v in pairs(a) do if not equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
function records.isEnvelope(env)
    local b = type(env) == 'table' and brands[env]
    return b and b.epoch == epoch and b.version == (versions[env.type .. '\0' .. env.id] or 0) and equal(env, b.snapshot) or false
end
local function returned(env)
    local result = brand(copy(env))
    aclSources[result] = copy(aclSources[env])
    return result
end
-- Persist only explicit additions for custom types, never a copy of derived membership grants.
function records.accessAcl(env, input)
    local source = aclSources[env]
    if not source then return records.cleanAcl(input or env.acl) end
    if input == nil then return records.cleanAcl(source.stored) end
    local out = records.cleanAcl(input)
    for _, field in ipairs({ 'departments', 'roles', 'people' }) do
        local inherited = {}
        for _, value in ipairs(source.defaults[field] or {}) do inherited[value] = true end
        local values = {}
        for _, value in ipairs(out[field] or {}) do
            if not inherited[value] then values[#values + 1] = value end
        end
        out[field] = #values > 0 and values or nil
    end
    return out
end
local function key(recordType, id) return recordType .. '\0' .. id end
-- Reads in flight compare the epoch first, so versions are reclaimed whenever it advances.
local versionCount = 0
function records.clear() cache = {}; epoch = epoch + 1; versions = {}; versionCount = 0; policy.touch() end
function records.forget(recordType, id)
    local k = key(recordType, tostring(id))
    if not versions[k] then
        versionCount = versionCount + 1
        if versionCount > 10000 then return records.clear() end
    end
    cache[k] = nil; versions[k] = (versions[k] or 0) + 1
    policy.touch()
end

local function mergeAcl(defaults, overrides)
    local out = {}
    for k, v in pairs(defaults or {}) do out[k] = v end
    for k, v in pairs(overrides or {}) do out[k] = v end
    for _, field in ipairs({ 'departments', 'roles', 'people' }) do
        local values, seen = {}, {}
        for _, list in ipairs({ defaults and defaults[field] or {}, overrides and overrides[field] or {} }) do
            for _, id in ipairs(list) do if not seen[id] then seen[id] = true; values[#values + 1] = id end end
        end
        out[field] = #values > 0 and values or nil
    end
    return out
end

---Batch custom defaults, stored overrides and tags under a single invalidation stamp.
function records.envelopes(recordType, ids, attempt)
    local def = types[recordType]
    local out, missing = {}, {}
    if not def then return out end
    local stamp, stamps = epoch, {}
    for _, id in ipairs(ids) do stamps[tostring(id)] = versions[key(recordType, tostring(id))] or 0 end
    for _, value in ipairs(ids) do
        local id = tostring(value)
        local hit = cache[key(recordType, id)]
        if hit then out[id] = returned(hit) else missing[#missing + 1] = id end
    end
    if #missing == 0 then return out end
    local defaults = {}
    local defaultError
    if def.envelopes then defaults, defaultError = def.envelopes(missing)
    elseif def.envelope then
        for _, id in ipairs(missing) do
            local value, err = def.envelope(id); defaults[id] = value
            if err then defaultError = err end
        end
    end
    if defaultError then return {}, defaultError end
    local rows = MySQL.query.await('SELECT record_id, department_id, author, visibility, acl FROM blue_mdt_records WHERE record_type = ? AND record_id IN (?)', { recordType, missing }) or {}
    local tagRows = MySQL.query.await('SELECT record_id, tag_id FROM blue_mdt_record_tags WHERE record_type = ? AND record_id IN (?)', { recordType, missing }) or {}
    local categories = require('server.core.categories').lookup(recordType, missing)
    -- Never return OR cache an envelope read across invalidation. Retry once, then fail closed.
    local stale = stamp ~= epoch
    for id, version in pairs(stamps) do if version ~= (versions[key(recordType, id)] or 0) then stale = true end end
    if stale then
        if (attempt or 0) < 1 then return records.envelopes(recordType, ids, 1) end
        return {}, 'stale'
    end
    local stored, tagMap = {}, {}
    for _, row in ipairs(rows) do stored[tostring(row.record_id)] = row end
    for _, row in ipairs(tagRows) do
        local id = tostring(row.record_id)
        tagMap[id] = tagMap[id] or {}; table.insert(tagMap[id], row.tag_id)
    end
    local count = 0
    for _ in pairs(cache) do count = count + 1 end
    if count + #missing > 4000 then cache = {} end
    for _, id in ipairs(missing) do
        local row, base = stored[id], defaults[id]
        if (not def.envelope and not def.envelopes and row) or base then
            local env = {
                type = recordType, id = id, category = categories[id],
                department = (not base) and row.department_id or base and base.department,
                author = base and base.author or row and row.author,
                visibility = row and row.visibility or base and base.visibility or 'internal',
                acl = mergeAcl(base and base.acl, row and validate.json(row.acl, {})),
                tags = tagMap[id] or {},
            }
            if base then env.author = base.author end
            if base then aclSources[env] = { defaults = base.acl or {}, stored = row and validate.json(row.acl, {}) or {} } end
            cache[key(recordType, id)] = env; out[id] = returned(env)
        end
    end
    return out
end
function records.envelope(recordType, id)
    if id == nil then return nil end
    local values, err = records.envelopes(recordType, { id })
    return values[tostring(id)], err
end

---@class MdtRecordCreate
---@field department integer? owning department (defaults to the actor's primary)
---@field visibility MdtVisibility?
---@field acl MdtAcl?
---@field tags integer[]?

-- Domain mutations are SQL statements supplied by trusted module code, in the SAME transaction as
-- the envelope. IDs must be chosen before the transaction (e.g. a UUID), never inserted beforehand.
local serial = require 'server.core.serial'
-- Actions a checked update may name instead of `edit`, and a create instead of `create` (a warrant request).
-- Read actions reach shared/named readers and the other ones have their own paths, so they never authorise a write.
local NOT_UPDATE_ACTIONS <const> = { view = true, list = true, search = true, read = true, create = true, delete = true, access = true, seal = true, publish = true }

---The lock every checked mutation, access change and tag change of one record holds. Reentrant for the
---holder, so `fn` may call records.update/setAccess/tags.set on the same record. `fn` must not take another
---record's lock: two records locked in opposite orders by two callers wait on each other forever.
function records.lock(recordType, id, fn, ...)
    assert(type(fn) == 'function', 'records.lock needs a function')
    return serial('record:' .. key(recordType, tostring(id)), fn, ...)
end

---Several records' locks at once, always taken in sorted key order, so two callers never wait on each other.
---`list` is { { type, id }, ... }. Call it holding no record lock; inside, records.update etc. on any listed
---record is reentrant. Use it for invariants spanning records (a link and the far side's status).
function records.lockMany(list, fn, ...)
    assert(type(fn) == 'function', 'records.lockMany needs a function')
    local keys, seen = {}, {}
    for _, r in ipairs(list) do
        local k = 'record:' .. key(r[1], tostring(r[2]))
        if not seen[k] then seen[k] = true; keys[#keys + 1] = k end
    end
    table.sort(keys)
    local args = table.pack(...)
    local function take(i)
        if i > #keys then return fn(table.unpack(args, 1, args.n)) end
        return serial(keys[i], take, i + 1)
    end
    return take(1)
end

-- options.check(a, env) runs under the record lock after the envelope read and before the permission
-- checks: the module's own conditions (status, the other side of a link). It may await; the read and the
-- check are redone once if policy moved meanwhile, then `stale`. Everything after it up to the transaction is synchronous.
local function mutation(subject, recordType, id, action, statements, options)
    options = options or {}
    if options.tags ~= nil then return nil, 'use_setTags' end
    local access = require 'server.core.access'
    local a = access.actor(subject)
    local def = types[recordType]
    id = validate.id(id)
    if not a or not def or not id then return nil, 'bad_request' end
    if type(statements) ~= 'table' or #statements == 0 then return nil, 'transaction_required' end
    local verb = options.action or action == 'update' and 'edit' or action
    if options.action ~= nil and (type(verb) ~= 'string' or not verb:match('^[%w_]+$') or NOT_UPDATE_ACTIONS[verb]) then return nil, 'bad_action' end
    if options.check ~= nil and type(options.check) ~= 'function' then return nil, 'bad_request' end
    return serial('record:' .. key(recordType, id), function()
        local env
        for attempt = 1, 3 do
            if attempt == 3 then return nil, 'stale' end
            local epoch = policy.epoch
            env = records.envelope(recordType, id)
            if action == 'create' and env then return nil, 'already_exists' end
            if action ~= 'create' and not env then return nil, 'not_found' end
            if options.check then
                local ok, reason = options.check(a, env and copy(env))
                if not ok then return nil, reason or 'refused' end
            end
            if not options.check or policy.epoch == epoch then break end
        end
        local department
        if action == 'create' then department = validate.int(options.department, 1) or a.primary else department = env.department end
        if department and not departments.get(department) then return nil, 'bad_department' end
        local visibility = options.visibility or (env and env.visibility) or 'internal'
        if not records.VISIBILITY[visibility] then return nil, 'bad_visibility' end
        -- An edit moving between categories needs access to both the original
        -- and the destination. The name is supplied by the validated module.
        if options.category and not require('server.core.categories').permits(a, recordType, department, options.category, false) then
            return nil, 'no_permission'
        end
        local target = env or brand({ type = recordType, id = id, department = department, category = options.category, visibility = 'internal', acl = {}, tags = {} })
        if not access.can(a, def.permission .. '.' .. verb, target) then return nil, 'no_permission' end
        if (visibility == 'sealed' or env and env.visibility == 'sealed') and not access.can(a, def.permission .. '.seal', target) then return nil, 'no_permission' end
        if visibility == 'public' and (not env or env.visibility ~= 'public') and not access.can(a, def.permission .. '.publish', target) then return nil, 'no_permission' end
        if action == 'update' and (options.acl ~= nil or options.visibility ~= nil or options.department ~= nil) then return nil, 'use_setAccess' end
        if action == 'create' and options.acl ~= nil and not access.can(a, def.permission .. '.access', target) then return nil, 'no_permission' end
        local queries = {}
        for _, q in ipairs(statements) do queries[#queries + 1] = q end
        if action == 'create' then
            queries[#queries + 1] = { query = 'INSERT INTO blue_mdt_records (record_type, record_id, department_id, author, visibility, acl) VALUES (?, ?, ?, ?, ?, ?)',
                values = { recordType, id, department, a.citizenid, visibility, json.encode(records.cleanAcl(options.acl)) } }
        elseif action == 'delete' then
            for _, tableName in ipairs({ 'blue_mdt_records', 'blue_mdt_record_tags', 'blue_mdt_revisions' }) do
                queries[#queries + 1] = { query = 'DELETE FROM ' .. tableName .. ' WHERE record_type = ? AND record_id = ?', values = { recordType, id } }
            end
            for name, doc in pairs(require('server.core.docs').types()) do
                if doc.record == recordType then
                    for _, pair in ipairs({ { 'blue_mdt_documents', 'doc_type' }, { 'blue_mdt_mentions', 'doc_type' }, { 'blue_mdt_revisions', 'record_type' } }) do
                        queries[#queries + 1] = { query = ('DELETE FROM %s WHERE %s = ? AND record_id = ?'):format(pair[1], pair[2]), values = { name, id } }
                    end
                end
            end
            queries[#queries + 1] = { query = 'DELETE FROM blue_mdt_mentions WHERE target_type = ? AND target_id = ?', values = { recordType, id } }
        end
        local committed
        local refused
        if action == 'delete' then committed = require('server.core.docs').withRecord(recordType, id, function()
            -- Room locks can await in-flight document work: re-authorise the live actor on a fresh envelope.
            if a.source and not require('server.core.actor').current(a) then refused = 'session_changed'; return false end
            local fresh = records.envelope(recordType, id)
            if not fresh then refused = 'not_found'; return false end
            if not access.can(a, def.permission .. '.delete', fresh)
                or fresh.visibility == 'sealed' and not access.can(a, def.permission .. '.seal', fresh) then refused = 'no_permission'; return false end
            return MySQL.transaction.await(queries)
        end)
        if refused then return nil, refused end
        else committed = MySQL.transaction.await(queries) end
        if not committed then return nil, 'transaction_failed' end
        records.forget(recordType, id)
        policy.changed({ type = recordType, id = id })
        require('server.core.audit').log(a, { action = 'record.' .. action, permission = def.permission .. '.' .. verb, record = { type = recordType, id = id } })
        return true
    end)
end

function records.create(a, recordType, id, statements, options)
    return mutation(a, recordType, id, 'create', statements, options)
end
---options.action: the action permission checked instead of `edit` (e.g. 'approve' checks '<permission>.approve');
---options.check(a, env): see mutation. Ownership, deny-wins, `.seal` on sealed records and the lock are unchanged.
function records.update(a, recordType, id, statements, options)
    if options and options.tags ~= nil then return nil, 'use_setTags' end
    if options and (options.acl ~= nil or options.visibility ~= nil or options.department ~= nil) then return nil, 'use_setAccess' end
    return mutation(a, recordType, id, 'update', statements, options and { action = options.action, check = options.check, category = options.category })
end
---A module's system writer: domain updates with no player behind them (a status after a verified payment),
---only on record types that module registered. No actor, so no permission check: the module's own server
---code decides. It takes the record lock, requires an existing envelope, cannot touch the envelope, and
---audits every write as `record.system` with the reason. It is a closure, never reachable from callback data.
-- Foundation tables a system write never names: envelopes, ACLs, tags, roles, documents and the audit.
-- Modules are trusted SQL authors; this stops an accidental envelope write, not a hostile module.
local CORE_TABLES <const> = { 'blue_mdt_audit', 'blue_mdt_department_jobs', 'blue_mdt_departments', 'blue_mdt_documents',
    'blue_mdt_mentions', 'blue_mdt_meta', 'blue_mdt_notifications', 'blue_mdt_permission_seeds', 'blue_mdt_profiles',
    'blue_mdt_record_tags', 'blue_mdt_records', 'blue_mdt_revisions', 'blue_mdt_role_grades', 'blue_mdt_role_members',
    'blue_mdt_role_permissions', 'blue_mdt_roles', 'blue_mdt_sharing', 'blue_mdt_tags' }
---@param moduleName string
function records.systemWriter(moduleName)
    local writer = {}
    function writer.update(recordType, id, statements, options)
        options = options or {}
        local def = types[recordType]
        id = validate.id(id)
        if not def or not id then return nil, 'bad_request' end
        if def.module ~= moduleName then return nil, 'not_owner' end
        local reason = validate.text(options.reason, 255)
        if not reason then return nil, 'reason_required' end
        if type(statements) ~= 'table' or #statements == 0 then return nil, 'transaction_required' end
        if options.check ~= nil and type(options.check) ~= 'function' then return nil, 'bad_request' end
        for _, q in ipairs(statements) do
            if type(q) ~= 'table' or type(q.query) ~= 'string' then return nil, 'bad_request' end
            local lower = q.query:lower()
            for _, core in ipairs(CORE_TABLES) do
                if lower:find(core .. '%f[^%w_]') then return nil, 'core_table' end
            end
        end
        return serial('record:' .. key(recordType, id), function()
            local env = records.envelope(recordType, id)
            if not env then return nil, 'not_found' end
            if options.check then
                local ok, why = options.check(copy(env))
                if not ok then return nil, why or 'refused' end
            end
            local queries = {}
            for _, q in ipairs(statements) do queries[#queries + 1] = q end
            if not MySQL.transaction.await(queries) then return nil, 'transaction_failed' end
            records.forget(recordType, id)
            policy.changed({ type = recordType, id = id })
            require('server.core.audit').log({ name = 'System (' .. moduleName .. ')' }, { action = 'record.system', record = { type = recordType, id = id }, details = { reason = reason } })
            return true
        end)
    end
    return writer
end

function records.delete(a, recordType, id, statements)
    return mutation(a, recordType, id, 'delete', statements)
end

policy.onChange(function(scope)
    if scope then records.forget(scope.type, scope.id) else records.clear() end
end)
require('server.core.actor').onInvalidate(function(src)
    if not src then records.clear(); return end
    local p = exports.qbx_core:GetPlayer(src)
    if p then records.forget('officer', p.PlayerData.citizenid) end
end)

---Titles for references, by type then id.
---@param recordType string
---@param ids string[]
---@param public boolean?
---@return table<string, MdtRecordInfo>
function records.info(recordType, ids, public)
    local def = types[recordType]
    if not def or #ids == 0 then return {} end

    local fn = public and def.publicInfo or def.info
    local ok, result = pcall(fn, ids)

    if not ok then
        lib.print.error(('record type %s info failed: %s'):format(recordType, result))
        return {}
    end

    return result or {}
end

function records.checkpoint()
    local saved = {}
    for name, def in pairs(types) do
        local copy = {}
        for k, v in pairs(def) do copy[k] = v end
        saved[name] = copy
    end
    return function() types = saved end
end

return records
