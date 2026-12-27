local mdt = require 'server.mdt'
local kinds <const> = {
    bulletin = { view = 'bulletins.view', sql = 'SELECT UNIX_TIMESTAMP(updated_at) FROM blue_mdt_bulletins WHERE id = ?' },
    sop = { view = 'sops.view', sql = 'SELECT version FROM blue_mdt_bulletins_sops WHERE id = ?' },
}

-- Personal reading position only. A receipt never counts as an SOP acknowledgement.
mdt.callback('dashboard.seen', { custom = true, maxBytes = 256, reason = 'Only the caller, after checking view access to the current edition.' }, function(a, data)
    local def = kinds[data.type]
    local id = mdt.validate.id(data.id)
    local marker = mdt.validate.int(data.marker, 1, 4294967295)
    if not def or not id or not marker then return nil, 'bad_request' end
    if not mdt.loaded('bulletins') or not mdt.can(a, 'dashboard.view') then return nil, 'no_permission' end
    local ref = { type = data.type, id = id }
    if not mdt.can(a, def.view, ref) then return nil, 'restricted' end
    local current = tonumber(MySQL.scalar.await(def.sql, { id }))
    if not mdt.can(a, 'dashboard.view') or not mdt.can(a, def.view, ref) then return nil, 'restricted' end
    if current ~= marker then return nil, 'stale' end
    MySQL.query.await([[INSERT INTO blue_mdt_dashboard_seen (citizenid, kind, record_id, marker) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE marker = GREATEST(marker, VALUES(marker))]], { a.citizenid, data.type, id, marker })
    return true
end)
