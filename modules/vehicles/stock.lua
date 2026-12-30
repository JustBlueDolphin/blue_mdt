-- Stock BOLOs reference a Qbox vehicle row, never a plate or a synthetic VIN.
local config = require('config.server').dispatchIntegration or {}
local mdt = require 'server.mdt'
local policy = require 'modules.vehicles.policy'
local stock = {}

-- A registry removed from the resource folder may still hold protected records.
stock.clean = [[NOT EXISTS (SELECT 1 FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'blue_vin_vehicles')
    AND NOT EXISTS (SELECT 1 FROM blue_mdt_vehicles_entries WHERE kind = 'vehicle')
    AND NOT EXISTS (SELECT 1 FROM blue_mdt_records WHERE record_type = 'vehicle')]]

-- These PAD SPACE collations ignore case and trailing spaces for plate equality.
-- MariaDB treats COLLATION(column) as a constant. Other collations, including
-- binary and NO PAD, keep the full normalized comparison for correctness.
local indexed = [[('utf8mb4_general_ci','utf8mb4_unicode_ci','utf8mb4_unicode_520_ci',
    'utf8mb4_uca1400_ai_ci','utf8mb3_general_ci','utf8mb3_unicode_ci','utf8_general_ci','utf8_unicode_ci')]]

-- Separate probes let a correlated BOLO lookup use the plate index for both
-- ordinary matches and the range of legacy plates beginning with a space.
stock.unique = [[NOT EXISTS (SELECT 1 FROM player_vehicles dup WHERE dup.id <> pv.id
    AND (dup.plate = TRIM(pv.plate) OR COLLATION(dup.plate) NOT IN ]] .. indexed .. [[)
    AND UPPER(TRIM(dup.plate)) = UPPER(TRIM(pv.plate)))
    AND NOT EXISTS (SELECT 1 FROM player_vehicles pad WHERE pad.id <> pv.id
    AND pad.plate LIKE ' %' AND UPPER(TRIM(pad.plate)) = UPPER(TRIM(pv.plate)))]]

-- Count every normalized match before opening the unique registration.
stock.byPlate = [[SELECT MAX(id) FROM player_vehicles CROSS JOIN (SELECT ? AS wantedPlate) input
    WHERE (plate = wantedPlate OR plate LIKE ' %' OR COLLATION(plate) NOT IN ]] .. indexed .. [[)
    AND UPPER(TRIM(plate)) = wantedPlate HAVING COUNT(*)=1]]

function stock.running()
    return config.stockVehicles ~= false and GetResourceState('blue_vin') == 'missing'
        and GetResourceState('qbx_vehicles') == 'started'
end

function stock.available()
    if not stock.running() then return false end
    local ok, clear = pcall(MySQL.scalar.await, 'SELECT ' .. stock.clean)
    return ok and (clear == 1 or clear == true) and stock.running()
end

function stock.id(subject)
    local digits = type(subject) == 'string' and subject:match('^q:([1-9]%d*)$')
    return digits and mdt.validate.int(digits, 1, 4294967295) or nil
end

-- Resolve one page at once. An inaccessible owner also hides the registration.
function stock.read(a, ids)
    local out = {}
    if #ids == 0 or not stock.running() or not mdt.can(a, 'vehicle.view')
        or not mdt.can(a, 'vehicle.create', nil, { silent = true }) then return out end
    local ok, rows = pcall(MySQL.query.await, [[SELECT pv.id, pv.plate, pv.vehicle AS model, pv.citizenid
        FROM player_vehicles pv WHERE pv.id IN (?) AND ]] .. stock.clean .. ' AND ' .. stock.unique, { ids })
    if not ok or type(rows) ~= 'table' then return out end
    local owners = {}
    for _, car in ipairs(rows) do
        if car.citizenid then owners[#owners + 1] = car end
    end
    local visible = {}
    if #owners > 0 and mdt.loaded('people') then
        for _, car in ipairs(mdt.filter(a, 'people.view', 'person', owners, 'citizenid')) do
            visible[car.id] = true
        end
    end
    if not stock.running() or not mdt.current(a) or not mdt.can(a, 'vehicle.view')
        or not mdt.can(a, 'vehicle.create', nil, { silent = true }) then return out end
    for _, car in ipairs(rows) do
        local plate = policy.plate(car.plate)
        if plate and (not car.citizenid or visible[car.id]) then
            out['q:' .. car.id] = { plate = plate, model = car.model }
        end
    end
    return out
end

return stock
