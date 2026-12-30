-- Two independent resources. Only exchange feature booleans, never the server configuration.
local config = require('config.server').dispatchIntegration or {}
local link = {}
local features = { 'reports', 'syncUpdates', 'shareReports', 'medical', 'beds', 'liveBoard',
    'status', 'callsigns', 'shortcuts', 'bulletins', 'plateFlags', 'permissions' }

function link.enabled(key)
    return config.enabled ~= false and config[key] ~= false
end

-- Only the local half is returned by the export. Calling back here would recurse.
function link.features(mdt)
    local result = { enabled = mdt.ready == true and config.enabled ~= false }
    for _, key in ipairs(features) do result[key] = result.enabled and link.enabled(key) end
    result.liveBoard = result.liveBoard and mdt.loaded('cad')
    result.permissions = result.permissions and mdt.loaded('cad')
    result.reports = result.reports and mdt.loaded('records')
    result.syncUpdates = result.syncUpdates and result.reports
    result.shareReports = result.shareReports and result.reports
    result.medical = result.medical and mdt.loaded('medical')
    result.beds = result.beds and mdt.loaded('medical')
    result.shortcuts = result.shortcuts and mdt.loaded('people')
    result.bulletins = result.bulletins and mdt.loaded('vehicles')
    result.plateFlags = result.plateFlags and mdt.loaded('vehicles') and mdt.loaded('people')
    return result
end

local function remote()
    if config.enabled == false or GetResourceState('blue_dispatch') ~= 'started' then return { enabled = false } end
    local ok, opts = pcall(function() return exports.blue_dispatch:GetMdtFeatures() end)
    if ok and type(opts) == 'table' then return opts end
    -- Dispatch 2.0 supports the original links only.
    return { liveBoard = false, syncUpdates = false }
end

function link.allows(key)
    if not link.enabled(key) then return false end
    local other = remote()
    return other.enabled ~= false and other[key] ~= false
end

-- Dispatch 2.1 checks the viewer before returning even a single call. Older boards
-- require the local service/assignment checks in records and medical.
function link.call(a, id, purpose)
    local other = remote()
    if not link.enabled(purpose) or other.enabled == false or other[purpose] == false then return end
    if other.scopedCalls == true then
        local call, service = exports.blue_dispatch:GetCallFor(a.source, id, purpose)
        if not call or type(service) ~= 'string' then return end
        return call, service
    end
    return (exports.blue_dispatch:GetCall(id))
end

function link.session(mdt)
    local result, other = link.features(mdt), remote()
    for key, value in pairs(result) do
        result[key] = value and other.enabled ~= false and other[key] ~= false
    end
    result.syncUpdates = result.reports and result.syncUpdates
    result.shareReports = result.reports and result.shareReports
    return result
end

function link.access(mdt, src)
    if not mdt.ready or not link.enabled('permissions') or not mdt.loaded('cad') then return nil, 'no_permission' end
    local departments = require 'server.core.departments'
    if not departments.available() then return nil, 'policy_unavailable' end
    local actor = require 'server.core.actor'
    local a = type(src) == 'number' and actor.get(src, true)
    if not a or not mdt.units.onDuty(a, a.primary) then return nil, 'off_duty' end
    local function granted(key)
        for _, id in ipairs(actor.granting(a, key)) do
            if id == a.primary then return true end
        end
        return false
    end
    local view = granted('cad.view')
    return { citizenid = a.citizenid, view = view, assign = view and granted('cad.assign') }
end

return link
