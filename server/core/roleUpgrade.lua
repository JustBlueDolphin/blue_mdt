-- Made with AI. One transaction per legacy department. Every source read that determines
-- a grant belongs to the same transaction as its writes, including the Qbox jobs snapshot.
local upgrade = {}

-- Explicit rows alone participated in rank inheritance. MIN makes any lower denial
-- override a grant. Peers at the same rank never inherited from each other. Neither
-- the live Everyone baseline nor implicit administrator privileges are stored here.
local INHERITED <const> = [[
    INSERT INTO blue_mdt_role_permissions (role_id, permission, effect)
    SELECT higher.id, p.permission, MIN(p.effect = 1)
    FROM blue_mdt_departments d
    JOIN blue_mdt_roles higher ON higher.department_id = d.id
    JOIN blue_mdt_roles lower_role ON lower_role.department_id = d.id AND lower_role.`rank` < higher.`rank`
    JOIN blue_mdt_role_permissions p ON p.role_id = lower_role.id
    WHERE d.id = ? AND d.access_version = 0
    GROUP BY higher.id, p.permission
    ON DUPLICATE KEY UPDATE effect = (blue_mdt_role_permissions.effect = 1 AND VALUES(effect) = 1)
]]

-- A role held through more than one job still has just one membership row. Match jobs
-- byte-for-byte as the Lua directory does. A duplicate is an existing individual grant:
-- preserve its scope, timestamp and granting officer, including unrestricted SQL NULL.
local MEMBERS <const> = [[
    INSERT INTO blue_mdt_role_members (role_id, citizenid, job_scope)
    SELECT r.id, pg.citizenid, COALESCE(JSON_ARRAYAGG(DISTINCT g.job ORDER BY g.job), '[]')
    FROM blue_mdt_departments d
    JOIN blue_mdt_roles r ON r.department_id = d.id
    JOIN blue_mdt_role_grades g ON g.role_id = r.id
    JOIN blue_mdt_department_jobs j ON j.department_id = d.id AND BINARY j.job = BINARY g.job
    JOIN player_groups pg ON pg.type = BINARY 'job' AND pg.`group` = BINARY g.job
        AND pg.grade = g.grade AND pg.grade >= j.min_grade
    WHERE d.id = ? AND d.access_version = 0
    GROUP BY r.id, pg.citizenid
    ON DUPLICATE KEY UPDATE job_scope = blue_mdt_role_members.job_scope
]]

local REMOVE_GRADES <const> = [[
    DELETE g FROM blue_mdt_role_grades g
    JOIN blue_mdt_roles r ON r.id = g.role_id
    JOIN blue_mdt_departments d ON d.id = r.department_id
    WHERE d.id = ? AND d.access_version = 0
]]

-- Existing minimum-rank ACLs must not change when a role is reordered. New roles never acquire this value.
local LEGACY_RANK <const> = [[
    UPDATE blue_mdt_roles r JOIN blue_mdt_departments d ON d.id = r.department_id
    SET r.legacy_rank = r.`rank`
    WHERE d.id = ? AND d.access_version = 0 AND r.legacy_rank IS NULL
]]

local function pendingDepartments()
    return assert(MySQL.query.await('SELECT id FROM blue_mdt_departments WHERE access_version = 0 ORDER BY id'),
        'cannot read the department upgrade list')
end

function upgrade.run()
    local pending = pendingDepartments()
    for _, dept in ipairs(pending) do
        local values = { dept.id }
        local ok = MySQL.transaction.await({
            { query = 'SELECT id FROM blue_mdt_departments WHERE id = ? FOR UPDATE', values = values },
            { query = INHERITED, values = values },
            { query = MEMBERS, values = values },
            { query = REMOVE_GRADES, values = values },
            { query = LEGACY_RANK, values = values },
            { query = 'UPDATE blue_mdt_departments SET access_version = 1 WHERE id = ? AND access_version = 0', values = values },
        })
        assert(ok, ('role conversion failed for department %d'):format(dept.id))
    end
    if #pending > 0 then
        assert(#pendingDepartments() == 0, 'incomplete department role conversion')
        lib.print.info(('converted %d departments to explicit roles'):format(#pending))
    end
end

return upgrade
