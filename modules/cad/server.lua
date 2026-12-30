-- Read-only view of the separate blue_dispatch board. Made with AI.
local mdt = require 'server.mdt'

-- Dispatch can use these grants for its own HUD even when the tablet page is hidden.
mdt.permission('cad.view', 'View live dispatch', 'See the calls, assignments and unit locations available to your service.', {
    category = 'Dispatch', default = { police = 0, ems = 0 },
})
mdt.permission('cad.assign', 'Manage dispatch calls', 'Assign units, split assignments, move and merge calls, and broadcast in Dispatch when it uses MDT roles.', {
    category = 'Dispatch', default = { police = 2, ems = 2 },
})

local services = { police = true, ems = true, hospital = true, dispatch = true }

-- A second department's roles must not carry over to this shift.
local function primaryGrant(a)
    if a.superadmin then return true end
    for _, id in ipairs(mdt.granting(a, 'cad.view')) do
        if id == a.primary then return true end
    end
    return false
end

mdt.callback('cad.board', { perm = 'cad.view', read = true }, function(a)
    local link = mdt.config.dispatchIntegration or {}
    if link.enabled == false or link.liveBoard == false then return nil, 'no_permission' end
    if not a.onduty then return nil, 'off_duty' end
    if not primaryGrant(a) then return nil, 'no_permission' end
    if not mdt.current(a) then return nil, 'session_changed' end
    if GetResourceState('blue_dispatch') ~= 'started' then return nil, 'dispatch_unavailable' end

    -- Dispatch owns service membership, sharing, handovers and map visibility.
    -- Never fall back to an unscoped list of calls or accept a source from the UI.
    local ok, board, err = pcall(function() return exports.blue_dispatch:GetMdtBoard(a.source) end)
    if not ok or GetResourceState('blue_dispatch') ~= 'started' then return nil, 'dispatch_unavailable' end
    if err == 'no_permission' or err == 'off_duty' then return nil, err end
    if err or type(board) ~= 'table' or type(board.me) ~= 'table'
        or type(board.calls) ~= 'table' or type(board.units) ~= 'table' then return nil, 'dispatch_unavailable' end
    if not services[board.me.service] or board.me.citizenid ~= a.citizenid then return nil, 'no_permission' end
    return board
end)
