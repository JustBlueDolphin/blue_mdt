-- Server-to-server radio bulletin feed. No actor accompanies these calls. Apply the
-- conservative intersection in SQL, in the same snapshot as the title and identity.
local policy = require 'modules.vehicles.policy'

-- Only ordinary internal/public envelopes, never an ACL-bearing tag. External
-- people and registered vehicles can legitimately have no stored overrides.
local function clear(alias, optional)
    local clause = ("(%s.visibility IN ('internal','public') AND NOT EXISTS (" ..
        "SELECT 1 FROM blue_mdt_record_tags rt LEFT JOIN blue_mdt_tags t ON t.id=rt.tag_id " ..
        "WHERE rt.record_type=%s.record_type AND rt.record_id=%s.record_id AND (t.id IS NULL OR t.acl IS NOT NULL)))")
        :format(alias, alias, alias)
    return optional and ('(' .. alias .. '.record_id IS NULL OR ' .. clause .. ')') or clause
end

local name = [[NULLIF(TRIM(CONCAT_WS(' ',JSON_UNQUOTE(JSON_EXTRACT(p.charinfo,'$.firstname')),
    JSON_UNQUOTE(JSON_EXTRACT(p.charinfo,'$.lastname')))), '')]]
local bolos = [[SELECT b.id, b.title AS text, UNIX_TIMESTAMP(b.created_at) AS created,
    pv.plate, pv.vehicle AS model, ]] .. name .. [[ AS name
    FROM blue_mdt_vehicles_entries b
    JOIN blue_mdt_records r ON r.record_type='bolo' AND r.record_id=b.id
    LEFT JOIN blue_mdt_vehicles_entries car ON car.kind='vehicle' AND car.id=b.subject
    LEFT JOIN blue_vin_vehicles vin ON vin.vin=CONVERT(car.subject USING utf8) AND vin.status NOT IN ('scratched','scrapped')
    LEFT JOIN player_vehicles pv ON pv.id=vin.vehicle_id
    LEFT JOIN players p ON p.citizenid=b.subject AND JSON_UNQUOTE(JSON_EXTRACT(b.payload,'$.subjectType'))='person'
    LEFT JOIN blue_mdt_records s ON s.record_type=JSON_UNQUOTE(JSON_EXTRACT(b.payload,'$.subjectType')) AND s.record_id=b.subject
    WHERE b.kind='bolo' AND b.status='open' AND ]] .. clear('r') .. [[ AND (
        (p.citizenid IS NOT NULL AND ]] .. clear('s', true) .. [[) OR
        (pv.id IS NOT NULL AND s.record_type='vehicle' AND ]] .. clear('s') .. [[))
    ORDER BY b.created_at DESC, b.id DESC]]

-- Equality on the unique plate index. EXISTS stops at the first visible
-- unexpired warrant for this owner. Do not expand the result with a VIN or ID.
local flags = 'SELECT ' .. name .. [[ AS owner,
    JSON_UNQUOTE(JSON_EXTRACT(p.metadata,'$.licences.driver')) AS driver,
    JSON_VALID(p.metadata) AS known,
    EXISTS(SELECT 1 FROM blue_mdt_people_warrants w
        JOIN blue_mdt_records r ON r.record_type='warrant' AND r.record_id=w.id
        WHERE w.citizenid=p.citizenid AND w.status='open' AND w.scope IS NULL AND w.expires_at>NOW() AND ]] .. clear('r') .. [[) AS wanted
    FROM player_vehicles pv
    JOIN players p ON p.citizenid=pv.citizenid
    JOIN blue_vin_vehicles vin ON vin.vehicle_id=pv.id AND vin.status NOT IN ('scratched','scrapped')
    LEFT JOIN blue_mdt_records car ON car.record_type='vehicle' AND car.record_id=CONCAT('v:',CONVERT(vin.vin USING utf8mb4) COLLATE utf8mb4_unicode_ci)
    LEFT JOIN blue_mdt_records person ON person.record_type='person' AND person.record_id=p.citizenid
    WHERE pv.plate=? AND ]] .. clear('car', true) .. ' AND ' .. clear('person', true) .. ' LIMIT 1'

return function(mdt, register)
    local function ready()
        return mdt.ready and mdt.loaded('vehicles') and GetResourceState('blue_vin') == 'started'
    end

    register('ActiveBolos', function()
        if not ready() then return nil, 'integration_unavailable' end
        local ok, rows = pcall(MySQL.query.await, bolos)
        if not ok or type(rows) ~= 'table' then return nil, 'integration_failed' end
        return rows
    end)

    register('PlateFlags', function(value)
        local result = { flags = {} }
        local plate = type(value) == 'string' and #value <= 16 and policy.plate(value)
        if not plate or not ready() or not mdt.loaded('people') then return result end
        local ok, row = pcall(MySQL.single.await, flags, { plate })
        if not ok or not row then return result end
        result.owner = row.owner
        if row.wanted == 1 or row.wanted == true then
            result.flags[1] = { kind = 'warrant', text = 'Owner has an open warrant', tone = 'red' }
        end
        if (row.known == 1 or row.known == true) and row.driver ~= 'true' and row.driver ~= '1' then
            result.flags[#result.flags + 1] = { kind = 'licence', text = 'Owner has no driver licence', tone = 'amber' }
        end
        return result
    end)
end
