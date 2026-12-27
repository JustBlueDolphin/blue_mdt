-- A level belongs only to one certification. Position 1 is the entry rank, the last is its lead.
local mdt = require 'server.mdt'
local policy = require 'modules.pd.policy'
local specialties = {}

function specialties.validate(input)
    if type(input) ~= 'table' or #input == 1 or #input > 10 then return end
    local titles, seen = {}, {}
    for key, value in pairs(input) do
        if type(key) ~= 'number' or key % 1 ~= 0 or key < 1 or key > #input then return end
        if type(value) ~= 'string' or value:find('%c') or (utf8.len(value) or 41) > 40 then return end
        local title = mdt.validate.text(value, 40)
        if not title or seen[title:lower()] then return end
        titles[key], seen[title:lower()] = title, true
    end
    for i = 1, #input do if not titles[i] then return end end
    return titles
end

function specialties.read(raw)
    if raw == nil then return {} end
    -- A malformed stored ladder must never make a specialist award a plain certification.
    return assert(specialties.validate(mdt.validate.json(raw)), 'Invalid certification ranks')
end

local definitions = json.decode(LoadResourceFile(GetCurrentResourceName(), 'modules/pd/specialties.json'))
local ready = {}

-- Initialise on first use so new departments do not need to restart the resource. A marker
-- survives edits, renames and archives. Existing definitions always win a name conflict.
function specialties.initialise(dept)
    local department = dept.id
    if dept.type ~= 'police' or ready[department] then return end
    mdt.records.lock('pd', department, function()
        if ready[department] then return end
        local key = 'pd:specialties:v1:' .. department
        if not MySQL.scalar.await('SELECT 1 FROM blue_mdt_meta WHERE `key` = ?', { key }) then
            local rows, values, now = {}, {}, os.time()
            for _, item in ipairs(definitions) do
                local ranks = assert(specialties.validate(item.ranks))
                rows[#rows + 1] = "(?, ?, ?, ?, ?, 'system', ?, 'system', ?)"
                for _, param in ipairs({ department, item.name, item.description, item.days, json.encode(ranks), now, now }) do
                    values[#values + 1] = param
                end
            end
            MySQL.query.await([[INSERT IGNORE INTO blue_mdt_pd_catalog
                (department_id, name, description, days, specialty_ranks, created_by, created_at, updated_by, updated_at)
                VALUES ]] .. table.concat(rows, ', '), values)
            MySQL.query.await("INSERT IGNORE INTO blue_mdt_meta (`key`, `value`) VALUES (?, '1')", { key })
        end
        ready[department] = true
    end)
end

-- Do not shift existing holders to different positions or silently give someone command.
-- This check includes offline and sealed holders. The department lock also covers all awards.
function specialties.forSave(dept, id, version, input)
    local ranks = {}
    if id then
        local item = MySQL.single.await([[SELECT version, specialty_ranks FROM blue_mdt_pd_catalog
            WHERE department_id = ? AND department_type = ? AND id = ?]], { dept.id, dept.type, id })
        if not item or item.version ~= version then return nil, 'stale' end
        ranks = specialties.read(item.specialty_ranks)
        if input and #input ~= #ranks then
            local held = MySQL.scalar.await([[SELECT 1 FROM blue_mdt_pd_events e
                WHERE e.department_id = ? AND e.department_type = ? AND e.certificate_id = ? AND e.kind <> 'revoke'
                AND NOT EXISTS (SELECT 1 FROM blue_mdt_pd_events n WHERE n.department_id = e.department_id
                    AND n.department_type = e.department_type AND n.citizenid = e.citizenid
                    AND n.certificate_id = e.certificate_id AND n.version > e.version)
                LIMIT 1]], { dept.id, dept.type, id })
            if held then return nil, 'ranks_in_use' end
        end
    end
    ranks = input or ranks
    return #ranks > 0 and json.encode(ranks) or ''
end

-- Command can appoint leads. A lead with certification rights can supervise the ranks
-- below them only in that specialism, while their own appointment is current.
function specialties.limit(can, ranks, own, now)
    if not can.certify or #ranks == 0 then return 0 end
    if can.manage then return #ranks end
    if own and own.kind ~= 'revoke' and own.specialty_rank == #ranks
        and (not own.expires_at or own.expires_at > now) then return #ranks - 1 end
    return 0
end

function specialties.authorise(a, dept, certificate, ranks, held, requested, now)
    local can = policy.capabilities(a, dept)
    local own
    if not can.manage then
        own = MySQL.single.await([[SELECT kind, specialty_rank, expires_at FROM blue_mdt_pd_events
            WHERE department_id = ? AND department_type = ? AND citizenid = ? AND certificate_id = ? ORDER BY version DESC LIMIT 1]],
            { dept.id, dept.type, a.citizenid, certificate })
    end
    local limit = specialties.limit(can, ranks, own, now)
    return limit > 0 and (not held or held <= limit) and requested <= limit, own and own.expires_at
end

return specialties
