local mdt = require 'server.mdt'
local M = require 'modules.medical.common'
local scene = require 'modules.medical.scene'

local function scope(a)
    local joins, policy, args = M.patientScope(a)
    return ' FROM blue_mdt_medical_entries e JOIN blue_mdt_medical_files f ON f.id=e.file_id'
        .. joins .. " WHERE e.kind='treatment' AND " .. policy, args
end

mdt.callback('medical.stats', { perm = 'medical.stats', read = true, cost = 3 }, function(a)
    if not M.role(a, 'clinical', 'medical.view') or not M.role(a, 'clinical', 'medical.stats') then return nil, 'no_permission' end
    local base, args = scope(a)
    local recent = base .. ' AND e.created_at >= CURRENT_DATE - INTERVAL 6 DAY'
    local daily = MySQL.query.await([[SELECT DATEDIFF(CURRENT_DATE,e.created_at) AS daysAgo,
        COUNT(DISTINCT e.file_id) AS patients, COUNT(*) AS visits, ROUND(AVG(NULLIF(e.minutes,0)),1) AS minutes]]
        .. recent .. ' GROUP BY DATE(e.created_at) ORDER BY daysAgo', args) or {}
    local totals = MySQL.single.await([[SELECT COUNT(*) AS bills, COALESCE(SUM(e.bill),0) AS amount]]
        .. base .. ' AND e.settled=0 AND e.bill>0', args) or {}
    local columns = {}
    for _, part in ipairs(scene.parts) do
        -- Every identifier and path comes from the fixed qbx_medical key list.
        columns[#columns + 1] = ("COUNT(JSON_VALUE(e.details,'$.injuries.%s')) AS %s"):format(part, part)
    end
    local counts = MySQL.single.await('SELECT ' .. table.concat(columns, ',') .. recent, args) or {}
    if not M.role(a, 'clinical', 'medical.stats') or not M.role(a, 'clinical', 'medical.view') then return nil, 'no_permission' end
    return { daily = daily, counts = counts, bills = totals.bills, amount = totals.amount }
end)
