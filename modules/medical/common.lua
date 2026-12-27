local mdt = require 'server.mdt'
local v = mdt.validate
local M = {}
local quiet = { silent = true }
local services = {
    clinical = { ems = true },
    legal = { police = true, doj = true },
    judge = { doj = true },
}

-- A custom Qbox job takes its service from the configured department. A manual
-- membership can also be primary, and some departments allow off-duty MDT use.
-- Neither substitutes for actually working the job. Recheck before job events arrive.
function M.role(a, service, perm)
    if not services[service] or not mdt.can(a, perm, nil, quiet) then return false end
    if a.superadmin then return true end
    local membership = a.memberships[a.primary]
    if not membership or not membership.active or not membership.viaJob or not a.onduty then return false end
    local department = mdt.directory.get(a.primary)
    if not department or not services[service][department.type] then return false end
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local data = player and player.PlayerData
    local job = data and data.job
    if not job or data.citizenid ~= a.citizenid or job.name ~= a.job or job.onduty ~= true
        or not job.grade or job.grade.level ~= a.grade then return false end
    for _, id in ipairs(mdt.granting(a, perm)) do
        if id == a.primary then return true end
    end
    return false
end

function M.can(a, service, perm, kind, id)
    return M.role(a, service, perm) and mdt.can(a, perm, { type = kind, id = id })
end

function M.clinical(a, file, action)
    if not file or not M.can(a, 'clinical', 'medical.view', 'person', file.citizenid)
        or not M.can(a, 'clinical', 'medical.view', 'patient', file.id) then return false end
    if not action then return true end
    local env = mdt.records.envelope('patient', file.id)
    return env and (env.visibility ~= 'sealed' or mdt.can(a, 'medical.seal', env, quiet))
        and M.role(a, 'clinical', 'medical.' .. action) and mdt.can(a, 'medical.' .. action, env, quiet)
end

function M.text(value, max, optional)
    if optional and value == nil then return '' end
    if type(value) ~= 'string' or #value > max * 4 or (utf8.len(value) or math.huge) > max then return end
    return v.text(value, max, optional)
end

function M.uuid()
    return v.id(MySQL.scalar.await('SELECT UUID()'))
end

-- Resolve back to the server's spelling before using a citizenid for a lock or policy.
function M.file(raw)
    local cid = v.citizenid(raw)
    if not cid then return end
    return MySQL.single.await([[SELECT f.id, f.citizenid, f.profile, f.warning, f.released, f.version,
        JSON_VALUE(p.charinfo,'$.firstname') AS firstName, JSON_VALUE(p.charinfo,'$.lastname') AS lastName,
        JSON_VALUE(p.charinfo,'$.birthdate') AS dob FROM blue_mdt_medical_files f
        JOIN players p ON p.citizenid=f.citizenid WHERE f.citizenid=?]], { cid })
end

-- The person and patient providers project ownerless, authorless envelopes.
-- Use exactly the same access predicates for board rows, counts and figures.
function M.patientScope(a)
    local file, args = mdt.sqlFilter(a, 'medical.view', 'patient', 'r')
    local person, params = mdt.sqlFilter(a, 'medical.view', 'person', 'c')
    for _, value in ipairs(params) do args[#args + 1] = value end
    local joins = [[ JOIN (SELECT record_id, NULL AS department_id, NULL AS author, visibility, acl
            FROM blue_mdt_records WHERE record_type='patient') r ON r.record_id=f.id
        JOIN (SELECT p.citizenid AS record_id, p.charinfo, NULL AS department_id, NULL AS author,
            COALESCE(s.visibility,'internal') AS visibility, COALESCE(s.acl,'{}') AS acl
            FROM players p LEFT JOIN blue_mdt_records s ON s.record_type='person' AND s.record_id=p.citizenid
        ) c ON c.record_id=f.citizenid ]]
    return joins, file .. ' AND ' .. person, args
end

-- ICU entries are clinical only. A disclosure order never includes them, even in its count.
function M.history(file, data, includeIcu)
    local page = v.page({ page = data.page, perPage = 10 }, 10)
    local icu = includeIcu == true and 1 or 0
    local rows = MySQL.query.await([[SELECT id, kind, signed_by AS clinician, service, details,
        minutes, bill, settled, UNIX_TIMESTAMP(created_at) AS at FROM blue_mdt_medical_entries
        WHERE file_id=? AND (?=1 OR kind<>'icu') ORDER BY id DESC LIMIT ? OFFSET ?]], { file.id, icu, page.perPage, page.offset }) or {}
    local total = MySQL.scalar.await("SELECT COUNT(*) FROM blue_mdt_medical_entries WHERE file_id=? AND (?=1 OR kind<>'icu')", { file.id, icu })
    for _, row in ipairs(rows) do
        row.details, row.settled = v.json(row.details, {}), v.bool(row.settled)
    end
    return {
        id = file.citizenid, name = (file.firstName or '') .. ' ' .. (file.lastName or ''), dob = file.dob,
        profile = v.json(file.profile, {}), warning = file.warning, released = v.bool(file.released),
        version = file.version, history = v.pageResult(rows, total, page),
    }
end

function M.log(a, file, action, snapshot)
    mdt.revisions.save(a, 'patient', file.id, snapshot, { summary = action, force = true })
    mdt.audit.log(a, { action = 'medical.' .. action, record = { type = 'patient', id = file.id } })
end

-- All entries share the file's access, record lock, revision history and transaction.
function M.write(a, file, action, statements, snapshot, check)
    if not M.clinical(a, file, action) then return nil, 'restricted' end
    return mdt.records.lock('patient', file.id, function()
        local ok, err = mdt.records.update(a, 'patient', file.id, statements, {
            action = action,
            check = function(actor)
                if not M.clinical(actor, file, action) then return false, 'restricted' end
                if check then return check(actor) end
                return true
            end,
        })
        if not ok then return nil, err end
        M.log(a, file, action, snapshot)
        return true
    end)
end

return M
