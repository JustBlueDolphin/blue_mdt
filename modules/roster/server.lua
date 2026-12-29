-- Made with AI. One roster row per department membership. The combined directory
-- adds a limited work listing without granting anyone officer-record access.
local mdt = require 'server.mdt'
local access = require 'modules.roster.access'
local validate = mdt.validate
local services <const> = { police = 0, doj = 0, ems = 0, civil = 0, lawyer = 0 }

mdt.permission('roster.view', 'See the roster', 'List department members and open officer profiles.', {
    category = 'Department', default = services,
})
mdt.permission('roster.directory', 'See the DPS directory', 'On duty, see names, job titles, callsigns and duty indicators across public service departments.', {
    category = 'Department', default = services,
})

local function scope(a, only)
    local full, allowed, ids, options, byId = {}, {}, {}, {}, {}
    local directory = access.directory(a)
    local granted = {}
    for _, id in ipairs(mdt.granting(a, 'roster.view')) do granted[id] = true end
    for _, dept in ipairs(mdt.directory.summary()) do
        local id = dept.id
        local localAccess = a.superadmin or granted[id]
        if localAccess or (directory and services[dept.type] and next(dept.jobs)) then
            if localAccess then full[#full + 1] = id end
            if not only or only == id then ids[#ids + 1] = id end
            allowed[#allowed + 1] = id
            byId[id] = { id = id, name = dept.name, short = dept.short, colour = dept.colour, type = dept.type }
            options[#options + 1] = byId[id]
        end
    end
    return { full = full, allowed = allowed, ids = ids, options = options, byId = byId, directory = directory, granted = granted }
end

-- Count, filter and render against the same snapshot. A second job does not
-- inherit the shift or operational status of the player's active department.
local function presence()
    local online, duty, players, shifts = {}, {}, {}, {}
    for _, id in ipairs(GetPlayers()) do
        local unit = mdt.actor(tonumber(id))
        if unit then
            local cid = unit.citizenid
            online[#online + 1] = cid
            players[cid] = unit
            if access.onDuty(unit, unit.primary) then
                local key = unit.primary .. ':' .. cid
                duty[#duty + 1] = key
                shifts[key] = true
            end
        end
    end
    if #online == 0 then online[1] = '' end
    if #duty == 0 then duty[1] = '' end
    return { online = online, duty = duty, players = players, shifts = shifts }
end

-- Mirror members.of and members.owner before filtering departments. Qbox
-- seniority selects the displayed job independently of access role priority.
-- Only legacy grade titles may be searched or displayed outside a department.
local base <const> = [[WITH raw_memberships AS (
    SELECT pg.citizenid, dj.department_id, pg.`group` AS job, pg.grade, COALESCE(d.access_version, 0) AS access_version
    FROM blue_mdt_department_jobs dj JOIN blue_mdt_departments d ON d.id = dj.department_id
    JOIN player_groups pg ON pg.type = 'job' AND pg.`group` = dj.job AND BINARY pg.`group` = dj.job AND pg.grade >= dj.min_grade
), job_roles AS (
    SELECT j.citizenid, j.department_id, role.id AS role_id, COALESCE(role.`rank`, 0) AS `rank`,
        CONCAT(j.job, ':', j.grade) AS grade_key, CASE WHEN j.access_version <> 1 THEN role.id END AS public_role_id,
        ROW_NUMBER() OVER (PARTITION BY j.citizenid, j.department_id
            ORDER BY CASE WHEN j.access_version = 1 THEN j.grade ELSE COALESCE(role.`rank`, 0) END DESC,
                BINARY j.job, COALESCE(role.`rank`, 0) DESC, role.id IS NULL, role.id) AS job_order
    FROM raw_memberships j
    LEFT JOIN blue_mdt_role_grades rg ON j.access_version <> 1 AND rg.job = j.job AND rg.grade = j.grade
    LEFT JOIN blue_mdt_roles role ON role.department_id = j.department_id
        AND (role.id = rg.role_id OR (j.access_version = 1 AND role.is_default = 1))
), assignments AS (
    SELECT citizenid, department_id, role_id, `rank`, grade_key, public_role_id, 1 AS via_job
    FROM job_roles WHERE job_order = 1
    UNION ALL
    SELECT rm.citizenid, role.department_id, role.id, role.`rank`, NULL, NULL, 0
    FROM blue_mdt_role_members rm JOIN blue_mdt_roles role ON role.id = rm.role_id
    WHERE rm.job_scope IS NULL OR EXISTS (
        SELECT 1 FROM raw_memberships j
        WHERE j.access_version = 1 AND j.department_id = role.department_id
            AND j.citizenid = rm.citizenid AND BINARY j.citizenid = rm.citizenid
            AND CASE WHEN JSON_VALID(rm.job_scope) THEN
                JSON_TYPE(rm.job_scope) = 'ARRAY' AND JSON_CONTAINS(rm.job_scope, JSON_QUOTE(j.job)) ELSE 0 END
    )
), candidates AS (
    SELECT citizenid, department_id, role_id, `rank`,
        MAX(via_job) OVER (PARTITION BY citizenid, department_id) AS employed,
        MAX(grade_key) OVER (PARTITION BY citizenid, department_id) AS grade_key,
        MAX(public_role_id) OVER (PARTITION BY citizenid, department_id) AS job_role_id,
        ROW_NUMBER() OVER (PARTITION BY citizenid, department_id ORDER BY `rank` DESC, role_id IS NULL, role_id) AS priority
    FROM assignments
), memberships AS (
    SELECT * FROM candidates WHERE priority = 1
), owners AS (
    SELECT citizenid, department_id, ROW_NUMBER() OVER (PARTITION BY citizenid
        ORDER BY employed DESC, CASE WHEN employed = 1 THEN `rank` ELSE 0 END DESC, department_id) AS position
    FROM memberships
), ownership AS (
    SELECT m.citizenid, o.department_id, JSON_ARRAYAGG(m.department_id) AS departments
    FROM memberships m JOIN owners o ON o.citizenid = m.citizenid AND o.position = 1
    GROUP BY m.citizenid, o.department_id
), ranked AS (
    SELECT m.*, m.department_id IN (?) AS full_access FROM memberships m WHERE m.department_id IN (?)
), r AS (
    SELECT own.citizenid AS record_id, own.department_id, NULL AS author,
        COALESCE(st.visibility, 'internal') AS visibility, st.acl AS stored_acl,
        JSON_SET(CASE WHEN JSON_TYPE(st.acl) = 'OBJECT' THEN st.acl ELSE JSON_OBJECT() END,
            '$.departments', JSON_MERGE_PRESERVE(own.departments, COALESCE(JSON_EXTRACT(st.acl, '$.departments'), JSON_ARRAY()))) AS acl
    FROM ownership own LEFT JOIN blue_mdt_records st ON st.record_type = 'officer' AND st.record_id = own.citizenid
)
SELECT %s FROM ranked m JOIN players p ON p.citizenid = m.citizenid
    JOIN r ON r.record_id = m.citizenid
    LEFT JOIN blue_mdt_profiles pr ON pr.citizenid = m.citizenid
    LEFT JOIN blue_mdt_roles title ON title.id = CASE WHEN m.full_access = 1 THEN m.role_id ELSE m.job_role_id END
    WHERE ((m.full_access = 1 AND %s)
        OR (m.full_access = 0 AND m.employed = 1 AND r.visibility IN ('internal', 'public')
            AND (r.stored_acl IS NULL OR JSON_LENGTH(r.stored_acl) = 0)
            AND NOT EXISTS (SELECT 1 FROM blue_mdt_record_tags rt JOIN blue_mdt_tags tag ON tag.id = rt.tag_id
                WHERE rt.record_type = 'officer' AND rt.record_id = r.record_id AND tag.acl IS NOT NULL)))]]

local function selectPage(a, data, page, view, live)
    local policy, policyParams = mdt.sqlFilter(a, 'officers.view', 'officer', 'r')
    local params = { view.full, view.ids }
    for _, v in ipairs(policyParams) do params[#params + 1] = v end
    local filters = ''
    if validate.bool(data.online) then
        filters = ' AND p.citizenid IN (?)'
        params[#params + 1] = live.online
    end
    if data.duty then
        local op = data.duty == 'on' and 'IN' or 'NOT IN'
        filters = filters .. " AND CONCAT(m.department_id, ':', p.citizenid) " .. op .. ' (?)'
        params[#params + 1] = live.duty
    end
    local query = validate.text(data.query, 48)
    if query then
        filters = filters .. [[ AND (p.citizenid LIKE ? OR pr.callsign LIKE ? OR title.name LIKE ?
            OR CONCAT(COALESCE(JSON_VALUE(p.charinfo, '$.firstname'), ''), ' ', COALESCE(JSON_VALUE(p.charinfo, '$.lastname'), '')) LIKE ?]]
        local like = validate.like(query)
        for _ = 1, 4 do params[#params + 1] = like end
        local matches = {}
        for key, title in pairs(mdt.members.gradeTitles()) do
            if title:lower():find(query:lower(), 1, true) then matches[#matches + 1] = key end
        end
        if #matches > 0 then
            filters = filters .. ' OR m.grade_key IN (?)'
            params[#params + 1] = matches
        end
        filters = filters .. ')'
    end
    local total = MySQL.scalar.await(base:format('COUNT(*)', policy) .. filters, params) or 0
    if total <= page.offset then return {}, total end
    local fields = [[p.citizenid, m.department_id, m.grade_key, r.department_id AS owner_id,
        COALESCE(title.`rank`, 0) AS `rank`, title.name AS role_name]]
    local order = ' ORDER BY p.citizenid IN (?) DESC, COALESCE(title.`rank`, 0) DESC, p.citizenid, m.department_id LIMIT ? OFFSET ?'
    params[#params + 1], params[#params + 2], params[#params + 3] = live.online, page.perPage, page.offset
    return MySQL.query.await(base:format(fields, policy) .. filters .. order, params) or {}, total
end

local function rowsFor(a, view, live, selected)
    local ids, seen, rows = {}, {}, {}
    for _, row in ipairs(selected) do
        if not seen[row.citizenid] then ids[#ids + 1] = row.citizenid end
        seen[row.citizenid] = true
    end
    local members, err = mdt.members.batch(ids)
    if err then return nil, err end
    local envelopes, failure = mdt.records.envelopes('officer', ids)
    if failure then return nil, failure end
    -- Stock Qbox can change offline jobs without sending an event. Invalidate
    -- every mismatch together before checking rights or auditing any views.
    -- records.forget advances the policy epoch, so the read dispatcher retries
    -- the entire count, page and access check once, then fails closed.
    local changed = {}
    for _, item in ipairs(selected) do
        local cid, id = item.citizenid, item.department_id
        local membership, env = access.membership(members[cid], id), envelopes[cid]
        local gradeKey = membership and membership.job and (membership.job .. ':' .. membership.grade)
        if not membership or not env or env.department ~= item.owner_id or gradeKey ~= item.grade_key
            or ((a.superadmin or view.granted[id]) and (membership.role ~= item.role_name or membership.rank ~= item.rank)) then
            changed[cid] = true
        end
    end
    if next(changed) then
        for cid in pairs(changed) do
            mdt.members.forget(cid)
            mdt.records.forget('officer', cid)
        end
        return nil, 'stale'
    end
    for _, item in ipairs(selected) do
        local cid, id = item.citizenid, item.department_id
        if not view.byId[id] then return nil, 'stale' end
        local member, env = members[cid], envelopes[cid]
        local membership = access.membership(member, id)
        local key = id .. ':' .. cid
        local row = {
            key = key, citizenid = cid, name = member.name, callsign = member.callsign, department = view.byId[id],
            role = item.role_name, rank = item.rank, online = live.players[cid] ~= nil, onDuty = live.shifts[key] == true,
            canOpen = false, canEdit = false,
        }
        if a.superadmin or view.granted[id] then
            local rights = access.rights(a, member, id)
            if not rights.canOpen or not mdt.can(a, 'officers.view', env) then return nil, 'stale' end
            row.canOpen, row.canEdit = true, rights.canEdit
            row.photo, row.lastSeen = member.photo, member.lastSeen
            row.status = row.onDuty and mdt.units.statusOf(live.players[cid]) or 'offduty'
        elseif not view.directory or not membership.job or mdt.access.guarded(env)
            or (env.visibility ~= 'internal' and env.visibility ~= 'public') then
            return nil, 'stale'
        end
        row.jobTitle = mdt.members.jobTitle(membership)
        rows[#rows + 1] = row
    end
    return rows
end

mdt.callback('roster.list', { read = true, perm = 'roster.view' }, function(a, data)
    if data.duty ~= nil and data.duty ~= 'on' and data.duty ~= 'off' then return nil, 'bad_request' end
    local only = validate.int(data.department, 1)
    if data.department ~= nil and not only then return nil, 'bad_request' end
    local view, page = scope(a, only), validate.page(data, 25)
    local result = validate.pageResult({}, 0, page)
    result.departments, result.departmentOptions = view.allowed, view.options
    if #view.ids == 0 then return result end
    local live = presence()
    local selected, total = selectPage(a, data, page, view, live)
    local rows, err = rowsFor(a, view, live, selected)
    if err then return nil, err end
    if view.directory and not access.directory(a) then return nil, 'stale' end
    result.rows, result.total = rows, total
    return result
end)

require 'modules.roster.editor'
