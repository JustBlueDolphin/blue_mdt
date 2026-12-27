-- A request only: identity, fees and proximity are checked again by the server.
-- Command messages are local to vehicles; unknown refusal codes remain visible.
local messages = {
    no_permission = 'You need impound create and edit permissions. Ask a department administrator.',
    outside_impound_zone = 'Move the vehicle into the selected lot drop-off zone, then retry.',
    unidentified_vehicle = 'This vehicle has no readable registered VIN. Verify its identity first.',
    bad_request = 'Check the selected lot and reason. Stay within six metres of an empty vehicle.',
    busy = 'The vehicle is held or a garage operation is in progress. Wait briefly, then retry.',
    occupied = 'Empty every seat before impounding the vehicle.',
    not_staff = 'You are not authorised to use this garage lot. Choose an authorised lot.',
    no_lot = 'The selected impound lot is unavailable. Choose another lot.',
    no_vehicle = 'The registered vehicle is unavailable. Verify its identity.',
    wrong_type = 'This lot does not accept this vehicle type. Choose a suitable lot.',
    state = 'The vehicle is not out in the world. Check its garage state before retrying.',
    removed_unregistered = 'Garages removed an unregistered vehicle; no impound was created.',
    integration_unavailable = 'A required vehicle service is offline. Retry when it is available.',
    integration_failed = 'The garage outcome is uncertain. Ask a vehicles manager to check before retrying.',
    vetoed = 'A garage policy refused this seizure. Ask garage staff to check the vehicle.',
    not_impounded = 'Garages reports that the vehicle is not impounded. Refresh its record.',
}
local function failureMessage(result)
    local code = result and result.error or 'no_response'
    if type(code) ~= 'string' then code = 'invalid_response' end
    return (messages[code] or 'Impound request refused. Check with garage staff before retrying.') .. ' (' .. code .. ')'
end

RegisterCommand('mdtimpound', function()
    local entity = lib.getClosestVehicle(GetEntityCoords(cache.ped), 6, false)
    if not entity or entity == 0 then return lib.notify({ title = 'MDT impound', description = 'No nearby vehicle.', type = 'error' }) end
    local options = lib.callback.await('blue_mdt:vehicles.impound.options', false, {})
    if not options or not options.ok then return lib.notify({ title = 'MDT impound', description = failureMessage(options), type = 'error' }) end
    local lots, reasons = {}, {}
    for _, lot in ipairs(options.data.lots) do lots[#lots+1] = { value = lot.key, label = lot.label } end
    for key, reason in pairs(options.data.reasons) do reasons[#reasons+1] = { value = key, label = ('%s (lot fee $%d, plus the lot\'s daily storage when the owner collects)'):format(reason.label, reason.fee) } end
    local form = lib.inputDialog('MDT impound', {
        { type = 'select', label = 'Impound lot', options = lots, required = true },
        { type = 'select', label = 'Reason and fees', options = reasons, required = true },
    })
    if not form then return end
    -- The server resolves and imports the authoritative VIN; displayed plates never establish identity.
    local result = lib.callback.await('blue_mdt:vehicles.impound.create', false, { netid = NetworkGetNetworkIdFromEntity(entity), lot = form[1], reason = form[2] })
    lib.notify({ title = 'MDT impound', description = result and result.ok and 'Vehicle impounded.' or failureMessage(result), type = result and result.ok and 'success' or 'error' })
end, false)

-- Returned only for the offline command-message contract test.
return failureMessage
