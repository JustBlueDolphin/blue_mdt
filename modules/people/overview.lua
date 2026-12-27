-- A person at one look: what an officer must know first, and one list of what happened. Every source keeps its own
-- permission and record check. A source the viewer may not read is left out without a word.
local mdt = require 'server.mdt'
local overview = {}

-- shortcut: the latest 40 of each source, the tables on the page hold the rest. Page it when that is too short.
---@param perm string
---@param kind string
---@param sql string with one %s for the policy, bound to r. The person is its first value.
local function read(a, perm, kind, sql, cid)
    if not mdt.can(a, perm, nil, { silent = true }) then return {} end
    local policy, params = mdt.sqlFilter(a, perm, kind, 'r')
    table.insert(params, 1, cid)
    -- qbx-lint: disable-next-line security/sql-concatenation
    return mdt.filter(a, perm, kind, MySQL.query.await(sql:format(policy), params) or {})
end

---@return { warrants: table[], bolos: table[] }
function overview.alerts(a, cid)
    return {
        warrants = read(a, 'warrants.view', 'warrant', [[SELECT x.id, x.title, x.scope FROM blue_mdt_people_warrants x
            JOIN blue_mdt_records r ON r.record_type='warrant' AND r.record_id=x.id
            WHERE x.citizenid=? AND x.status='open' AND x.expires_at>NOW() AND %s ORDER BY x.created_at DESC LIMIT 40]], cid),
        bolos = mdt.loaded('vehicles') and read(a, 'bolo.view', 'bolo', [[SELECT x.id, x.title FROM blue_mdt_vehicles_entries x
            JOIN blue_mdt_records r ON r.record_type='bolo' AND r.record_id=x.id
            WHERE x.subject=? AND x.kind='bolo' AND x.status='open' AND %s ORDER BY x.created_at DESC LIMIT 40]], cid) or {},
    }
end

---Newest first. `kind` says which page `id` opens; a car opens by its plate.
---@return { kind: string, id: string?, at: integer, title: string, note: string? }[]
function overview.timeline(a, cid)
    local out = {}
    local function add(kind, rows, shape)
        for _, row in ipairs(rows) do
            local event = shape(row)
            event.kind, event.at = kind, tonumber(row.at) or 0
            out[#out + 1] = event
        end
    end

    if mdt.loaded('records') then
        add('report', read(a, 'reports.view', 'report', [[SELECT x.id, x.number, x.title, p.role,
            UNIX_TIMESTAMP(COALESCE(x.occurred_at, x.created_at)) AS at
            FROM blue_mdt_reports_people p JOIN blue_mdt_reports x ON x.id=p.report_id
            JOIN blue_mdt_records r ON r.record_type='report' AND r.record_id=x.id
            WHERE p.citizenid=? AND %s ORDER BY x.created_at DESC LIMIT 40]], cid),
            function(row) return { id = row.id, title = ('#%s %s'):format(row.number, row.title), note = row.role } end)
    end
    add('warrant', read(a, 'warrants.view', 'warrant', [[SELECT x.id, x.title, UNIX_TIMESTAMP(x.created_at) AS at,
        IF(x.status='open' AND x.expires_at<=NOW(),'expired',x.status) AS note FROM blue_mdt_people_warrants x
        JOIN blue_mdt_records r ON r.record_type='warrant' AND r.record_id=x.id
        WHERE x.citizenid=? AND %s ORDER BY x.created_at DESC LIMIT 40]], cid),
        function(row) return { id = row.id, title = row.title, note = row.note } end)
    add('sentence', read(a, 'sentences.view', 'sentence', [[SELECT x.id, x.title, x.fine, x.jail_months,
        UNIX_TIMESTAMP(x.created_at) AS at FROM blue_mdt_people_sentences x
        JOIN blue_mdt_records r ON r.record_type='sentence' AND r.record_id=x.id
        WHERE x.citizenid=? AND x.expunged_at IS NULL AND %s ORDER BY x.created_at DESC LIMIT 40]], cid),
        function(row) return { id = row.id, title = row.title, note = ('$%s, %s months'):format(row.fine, row.jail_months) } end)

    local person = { type = 'person', id = cid }
    if mdt.can(a, 'people.licenses_view', person, { silent = true }) then
        add('licence', MySQL.query.await([[SELECT JSON_VALUE(snapshot,'$.license') AS license,
            JSON_VALUE(snapshot,'$.enabled') AS enabled, UNIX_TIMESTAMP(created_at) AS at FROM blue_mdt_revisions
            WHERE record_type='person' AND record_id=? AND JSON_VALUE(snapshot,'$.license') IS NOT NULL
            AND JSON_VALUE(snapshot,'$.applied') IN ('true','1') ORDER BY revision DESC LIMIT 40]], { cid }) or {},
            function(row)
                local on = tostring(row.enabled)
                return { title = ('%s licence %s'):format(row.license, (on == 'true' or on == '1') and 'granted' or 'revoked') }
            end)
    end
    -- Cars they own now, by the day they got them. A scratched VIN or a protected vehicle record never shows.
    if mdt.can(a, 'people.vehicles', person, { silent = true }) and mdt.loaded('vehicles') and GetResourceState('blue_vin') == 'started' then
        local ok, rows = pcall(MySQL.query.await, [[SELECT CONCAT('v:',c.vin) AS record, c.plate, c.model,
            UNIX_TIMESTAMP(COALESCE(MAX(h.created_at), c.created_at)) AS at FROM blue_vin_vehicles c
            LEFT JOIN blue_vin_history h ON h.vin=c.vin AND h.event IN ('registered','sold','transfer')
            WHERE c.citizenid=? AND c.status NOT IN ('scratched','scrapped') AND c.plate IS NOT NULL
            GROUP BY c.vin ORDER BY at DESC LIMIT 40]], { cid })
        local ids, open = {}, {}
        for i, row in ipairs(ok and rows or {}) do ids[i] = row.record end
        local records = #ids > 0 and mdt.records.envelopes('vehicle', ids) or {}
        for _, row in ipairs(ok and rows or {}) do
            local record = records[row.record] -- most cars were never opened in the MDT and have none
            if not record or mdt.can(a, 'vehicle.view', record, { silent = true }) then open[#open + 1] = row end
        end
        add('vehicle', open, function(row) return { id = row.plate, title = ('%s %s'):format(row.model or 'Vehicle', row.plate), note = 'Registered to them' } end)
    end

    table.sort(out, function(x, y)
        if x.at ~= y.at then return x.at > y.at end
        return x.kind .. (x.id or x.title) < y.kind .. (y.id or y.title)
    end)
    return out
end

return overview
