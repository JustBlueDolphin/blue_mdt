-- Staff notices have their own audience. Bulletin sharing, public visibility and the
-- collaborative editor never expand it or change text somebody already acknowledged.
local mdt = require 'server.mdt'
local validate = mdt.validate
local notices = {}

local VIEW <const> = 'bulletins.view'
local MANAGE <const> = 'bulletins.notices'
local BLOCK <const> = 'bulletins.block'
local SILENT <const> = { silent = true }

local function includes(list, id)
    for _, value in ipairs(list) do if value == id then return true end end
    return false
end

-- Some departments accept off-duty membership. A staff notice still requires the
-- character's current on-duty job, even if its event hasn't invalidated the actor yet.
local function fresh(a)
    if a and a.webDesk then return mdt.current(a) end
    if not (a and a.onduty and mdt.current(a)) then return false end
    local player = exports.qbx_core:GetPlayer(a.gameSource or a.source)
    local data = player and player.PlayerData
    local job = data and data.job
    return job and data.citizenid == a.citizenid and job.onduty == true and job.name == a.job
        and job.grade and job.grade.level == a.grade
end

local function holds(a, permission, department)
    return a.superadmin or includes(mdt.granting(a, permission), department)
end

local function manages(a, department)
    return fresh(a) and holds(a, VIEW, department) and holds(a, MANAGE, department)
        and (a.superadmin or a.memberships[department] and a.memberships[department].active)
        and fresh(a) or false
end

local function receives(a, row)
    local membership = a.memberships[row.department]
    return membership and membership.active and (not row.role or membership.roles[row.role])
        and holds(a, VIEW, row.department) and fresh(a) or false
end

-- Role ids are globally unique. Collect only roles actually held in the departments
-- granting view. The zero sentinel keeps an empty IN list valid without granting a role.
local function scope(a, managing)
    local ids, roles = {}, { 0 }
    if not fresh(a) then return ids, roles end
    if managing and a.superadmin then
        for id in pairs(mdt.directory.all()) do ids[#ids + 1] = id end
    else
        for _, id in ipairs(a.superadmin and a.departments or mdt.granting(a, VIEW)) do
            local member = a.memberships[id]
            if member and member.active and (not managing or holds(a, MANAGE, id)) then
                ids[#ids + 1] = id
                for role in pairs(member.roles) do roles[#roles + 1] = role end
            end
        end
    end
    return ids, roles
end

local function log(a, action, row)
    -- No title, body or roster in the management audit.
    mdt.audit.log(a, {
        action = 'bulletins.notices.' .. action,
        record = { type = 'department', id = row.department },
        details = { notice = row.id, version = row.version, role = row.role, blocking = row.blocking, expiresAt = row.expiresAt },
    })
end

local FIELDS <const> = [[n.id, n.version, n.department_id AS department, n.role_id AS `role`, n.role_name AS roleName,
    n.title, n.blocking, n.published_name AS publishedName, UNIX_TIMESTAMP(n.published_at) AS at,
    UNIX_TIMESTAMP(n.expires_at) AS expiresAt, UNIX_TIMESTAMP(n.withdrawn_at) AS withdrawnAt,
    UNIX_TIMESTAMP(n.superseded_at) AS supersededAt, UNIX_TIMESTAMP(r.read_at) AS readAt,
    UNIX_TIMESTAMP(r.acknowledged_at) AS acknowledgedAt]]
local SOURCE <const> = [[ FROM blue_mdt_bulletins_notices n LEFT JOIN blue_mdt_bulletins_notice_receipts r
    ON r.notice_id = n.id AND r.version = n.version AND r.citizenid = ? WHERE ]]
local AUDIENCE <const> = 'n.department_id IN (?) AND (n.role_id IS NULL OR n.role_id IN (?))'
local ACTIVE <const> = 'n.superseded_at IS NULL AND n.withdrawn_at IS NULL AND (n.expires_at IS NULL OR n.expires_at > NOW())'
local PENDING <const> = SOURCE .. AUDIENCE .. ' AND ' .. ACTIVE .. ' AND n.blocking = 1 AND r.acknowledged_at IS NULL'

local function active(row)
    return not row.withdrawnAt and not row.supersededAt and (not row.expiresAt or row.expiresAt > os.time())
end

local function describe(a, row, detail)
    row.blocking = row.blocking == 1 or row.blocking == true
    row.expired = row.expiresAt ~= nil and row.expiresAt <= os.time()
    row.recipient = receives(a, row)
    if detail then
        local manage = manages(a, row.department)
        row.can = { track = manage, edit = manage and not row.supersededAt and (not row.blocking or holds(a, BLOCK, row.department)) }
    end
    return row
end

local function get(a, id, version)
    local condition = version and 'n.id = ? AND n.version = ?' or 'n.id = ? AND n.superseded_at IS NULL'
    local row = MySQL.single.await('SELECT ' .. FIELDS .. ', n.body' .. SOURCE .. condition, { a.citizenid, id, version })
    return row and describe(a, row, true)
end

-- Normal MDT callbacks need only a yes/no answer. Cache negative decisions for
-- the live actor only. Publishing or withdrawing invalidates them synchronously.
-- A positive result is always checked in SQL, so time expiry can clear it too.
local cleared = setmetatable({}, { __mode = 'k' })
local generation = 0

local function outstanding(a, includeText)
    if not mdt.current(a) then return nil, 'session_changed' end
    if a.superadmin or (not a.onduty and not a.webDesk) or #a.departments == 0 then return 0 end
    if not fresh(a) then return nil, 'session_changed' end
    local ok, err = mdt.can(a, VIEW, nil, SILENT)
    if not ok then
        if err == 'no_permission' then return 0 end
        return nil, err
    end
    local stamp = generation
    local hit = cleared[a]
    if not includeText and hit and hit.stamp == stamp and hit.untilAt > os.time() then return 0 end
    local ids, roles = scope(a, false)
    if #ids == 0 or not fresh(a) then return nil, 'session_changed' end
    local params = { a.citizenid, ids, roles }
    local count = MySQL.scalar.await('SELECT COUNT(*)' .. PENDING, params)
    if type(count) ~= 'number' then return nil, 'notice_unavailable' end
    local row
    if includeText and count > 0 then
        row = MySQL.single.await('SELECT ' .. FIELDS .. ', n.body' .. PENDING .. ' ORDER BY n.published_at, n.id LIMIT 1', params)
        if not row or not active(row) or not receives(a, row) then return nil, 'stale' end
        describe(a, row, false)
    end
    if generation ~= stamp then return nil, 'stale' end
    if not fresh(a) then return nil, 'session_changed' end
    if count == 0 then cleared[a] = { stamp = stamp, untilAt = os.time() + 30 } end
    return count, row
end

function notices.blocked(a)
    local count, err = outstanding(a, false)
    if count == nil then return nil, err end
    return count > 0
end

mdt.callback('bulletins.notices.pending', { read = true, custom = true, reason = 'Returns only the live on-duty caller’s first outstanding notice, never another person’s queue.' }, function(a)
    local count, row = outstanding(a, true)
    if count == nil then return nil, row end
    return { remaining = count, notice = row, now = os.time() }
end)

mdt.callback('bulletins.notices.meta', { read = true, perm = 'bulletins.view' }, function(a)
    local homes = {}
    for _, id in ipairs(scope(a, true)) do
        local dept = mdt.directory.get(id)
        if dept then
            local roles = {}
            for i, role in ipairs(dept.roles) do roles[i] = { id = role.id, name = role.name } end
            homes[#homes + 1] = { id = id, roles = roles, canBlock = holds(a, BLOCK, id) }
        end
    end
    if not fresh(a) then return nil, 'off_duty' end
    return { homes = homes }
end)

local FILTERS <const> = { active = true, unread = true, acknowledged = true, managed = true, archive = true }
mdt.callback('bulletins.notices.list', { read = true, perm = 'bulletins.view' }, function(a, data)
    local filter = validate.enum(data.filter or 'active', FILTERS)
    local query = data.query == nil and '' or validate.text(data.query, 64, true)
    if not filter or not query then return nil, 'bad_request' end
    local managing = filter == 'managed' or filter == 'archive'
    local ids, roles = scope(a, managing)
    if #ids == 0 then return nil, 'no_permission' end
    local base = SOURCE .. (managing and 'n.department_id IN (?)' or AUDIENCE)
    local params = { a.citizenid, ids }
    if not managing then params[#params + 1] = roles end
    if filter == 'archive' then
        base = base .. ' AND n.superseded_at IS NULL AND (n.withdrawn_at IS NOT NULL OR n.expires_at <= NOW())'
    else
        base = base .. ' AND ' .. ACTIVE
    end
    if filter == 'unread' then base = base .. ' AND (r.read_at IS NULL OR (n.blocking = 1 AND r.acknowledged_at IS NULL))' end
    if filter == 'acknowledged' then base = base .. ' AND r.acknowledged_at IS NOT NULL' end
    if query ~= '' then base = base .. ' AND n.title LIKE ?'; params[#params + 1] = validate.like(query) end

    local page = validate.page(data, 20)
    local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params)
    params[#params + 1], params[#params + 2] = page.perPage, page.offset
    local rows = MySQL.query.await('SELECT ' .. FIELDS .. base .. ' ORDER BY n.blocking DESC, n.published_at DESC, n.id DESC LIMIT ? OFFSET ?', params)
    if not total or not rows then return nil, 'notice_unavailable' end
    for _, row in ipairs(rows) do
        describe(a, row, false)
        if managing and not manages(a, row.department) or not managing and (not row.recipient or not active(row)) then return nil, 'stale' end
    end
    if not fresh(a) then return nil, 'session_changed' end
    return validate.pageResult(rows, total, page)
end)

mdt.callback('bulletins.notices.get', { read = true, perm = 'bulletins.view' }, function(a, data)
    local id, version = validate.id(data.id), validate.int(data.version, 1)
    if not id or data.version ~= nil and not version then return nil, 'bad_request' end
    local row = get(a, id, version)
    if not row or not (row.can.track or row.recipient and active(row)) or not fresh(a) then return nil, 'restricted' end
    return row
end)

-- An invalidation must also reach the previous audience when a revision narrows it.
-- It never contains an id, title, receipt or member identity.
local function changed(row, previous)
    generation = generation + 1
    local blocking = row.blocking or previous and previous.blocking or false
    mdt.broadcast('bulletins.noticesChanged', { blocking = blocking }, function(reader)
        return receives(reader, row) or previous and receives(reader, previous) or manages(reader, row.department)
    end)
end

local function text(value, limit)
    local clean = validate.text(value, limit + 1)
    if clean and utf8.len(clean) <= limit then return clean end
end

mdt.callback('bulletins.notices.publish', { perm = 'bulletins.notices', maxBytes = 24000 }, function(a, data)
    local id, version = validate.id(data.id), validate.int(data.version, 1, 4294967294)
    local title, body = text(data.title, 120), text(data.body, 4000)
    local department = validate.int(data.department, 1)
    local role = validate.int(data.role == nil and 0 or data.role, 0)
    local expires = data.expiresAt
    if not title or not body or not department or not role or type(data.blocking) ~= 'boolean'
        or data.id ~= nil and (not id or not version) or data.id == nil and data.version ~= nil then return nil, 'bad_request' end
    if expires ~= nil and expires ~= false then
        expires = validate.int(expires, os.time() + 1, os.time() + 366 * 86400)
        if not expires then return nil, 'bad_expiry' end
    end
    if not manages(a, department) then return nil, 'no_permission' end
    id = id or validate.id(MySQL.scalar.await('SELECT UUID()'))
    if not id then return nil, 'server_error' end

    return mdt.records.lock('notice', id, function()
        local before = version and get(a, id) or nil
        if version and (not before or before.department ~= department) then return nil, 'no_permission' end
        if before and before.version ~= version then return nil, 'version_changed' end
        if (data.blocking or before and before.blocking) and not holds(a, BLOCK, department) then return nil, 'no_permission' end
        if not mdt.directory.get(department) or not manages(a, department) then return nil, 'no_permission' end
        local target = role > 0 and mdt.directory.role(role)
        if role > 0 and (not target or target.department ~= department) then return nil, 'bad_role' end
        if expires and expires <= os.time() then return nil, 'bad_expiry' end

        local nextVersion = (version or 0) + 1
        local queries = {}
        if before then
            queries[1] = {
                query = 'UPDATE blue_mdt_bulletins_notices SET superseded_at = NOW() WHERE id = ? AND version = ? AND superseded_at IS NULL',
                values = { id, version },
            }
        end
        queries[#queries + 1] = {
            query = [[INSERT INTO blue_mdt_bulletins_notices (id, version, department_id, role_id, role_name,
                title, body, blocking, expires_at, published_by, published_name)
                VALUES (?, ?, ?, NULLIF(?, 0), NULLIF(?, ''), ?, ?, ?, FROM_UNIXTIME(NULLIF(?, 0)), ?, ?)]],
            values = { id, nextVersion, department, role, target and target.name or '', title, body, data.blocking and 1 or 0,
                expires or 0, a.citizenid, a.name },
        }
        -- The composite key arbitrates an external concurrent republication. Nothing
        -- supersedes the existing version until the new version commits with it.
        if not MySQL.transaction.await(queries) then return nil, 'transaction_failed' end
        local row = { id = id, version = nextVersion, department = department, role = target and target.id or nil,
            blocking = data.blocking, expiresAt = expires or nil }
        log(a, 'publish', row)
        changed(row, before)
        return { id = id, version = nextVersion }
    end)
end)

mdt.callback('bulletins.notices.withdraw', { perm = 'bulletins.notices' }, function(a, data)
    local id, version = validate.id(data.id), validate.int(data.version, 1)
    if not id or not version then return nil, 'bad_request' end
    return mdt.records.lock('notice', id, function()
        local row = get(a, id)
        if not row or not row.can.edit or not fresh(a) then return nil, 'no_permission' end
        if row.version ~= version then return nil, 'version_changed' end
        if not active(row) then return nil, 'notice_closed' end
        local written = MySQL.update.await([[UPDATE blue_mdt_bulletins_notices SET withdrawn_at = NOW(), withdrawn_by = ?
            WHERE id = ? AND version = ? AND superseded_at IS NULL AND withdrawn_at IS NULL
            AND (expires_at IS NULL OR expires_at > NOW())]], { a.citizenid, id, version })
        if written ~= 1 then return nil, 'notice_closed' end
        log(a, 'withdraw', row)
        changed(row)
        return true
    end)
end)

-- Both actions bind identity on the server. The lock spans the current-version
-- check and write, and SQL also tests expiry at execution time. A retry returns
-- the original timestamps and never produces a second audit entry.
local function receive(a, data, acknowledge)
    local id, version = validate.id(data.id), validate.int(data.version, 1)
    if not id or not version then return nil, 'bad_request' end
    return mdt.records.lock('notice', id, function()
        local row = get(a, id)
        if not row or not row.recipient or not fresh(a) then return nil, 'restricted' end
        if row.version ~= version then return nil, 'version_changed' end
        if not active(row) then return nil, 'notice_closed' end
        if acknowledge and not row.blocking then return nil, 'bad_request' end
        if acknowledge and not row.readAt then return nil, 'notice_unread' end
        if not row.readAt or acknowledge and not row.acknowledgedAt then
            local written
            if acknowledge then
                written = MySQL.update.await([[UPDATE blue_mdt_bulletins_notice_receipts SET acknowledged_at = NOW()
                    WHERE notice_id = ? AND version = ? AND citizenid = ? AND acknowledged_at IS NULL
                    AND EXISTS (SELECT 1 FROM blue_mdt_bulletins_notices n WHERE n.id = ? AND n.version = ?
                    AND n.blocking = 1 AND ]] .. ACTIVE .. ')', { id, version, a.citizenid, id, version })
            else
                written = MySQL.update.await([[INSERT IGNORE INTO blue_mdt_bulletins_notice_receipts (notice_id, version, citizenid, name)
                    SELECT n.id, n.version, ?, ? FROM blue_mdt_bulletins_notices n WHERE n.id = ? AND n.version = ? AND ]] .. ACTIVE,
                    { a.citizenid, a.name, id, version })
            end
            if written == 1 then
                log(a, acknowledge and 'acknowledge' or 'read', row)
                mdt.broadcast('bulletins.noticeReceipts', {}, function(reader) return manages(reader, row.department) end)
            end
            row = get(a, id)
            if not row or not row.recipient or not fresh(a) then return nil, 'restricted' end
            if row.version ~= version then return nil, 'version_changed' end
            if not active(row) then return nil, 'notice_closed' end
            if not row.readAt or acknowledge and not row.acknowledgedAt then return nil, 'notice_unavailable' end
        end
        return { readAt = row.readAt, acknowledgedAt = row.acknowledgedAt }
    end)
end

mdt.callback('bulletins.notices.read', { perm = 'bulletins.view' }, function(a, data)
    return receive(a, data, false)
end)

mdt.callback('bulletins.notices.acknowledge', { perm = 'bulletins.view' }, function(a, data)
    return receive(a, data, true)
end)

-- Pending is a current-roster comparison. Match exact role ids for each qualifying
-- job, including offline staff. A historical receipt is retained
-- even if its owner has left the audience. This never authorises a live callback.
local function roster(row)
    local directory = mdt.directory.all()
    local dept = directory[row.department]
    if not dept then return nil, 'restricted' end
    local members, err = mdt.members.of({ row.department })
    if err then return nil, err end
    if not next(members) then return {} end

    -- members.of reports one job per department. Another job can qualify for a
    -- different audience. Check each job independently, including denials in
    -- other departments that would be active while working that job.
    local ids, roles, manual = {}, {}, {}
    for cid in pairs(members) do ids[#ids + 1] = cid end
    for id, owner in pairs(directory) do
        for _, role in ipairs(owner.roles) do
            if id == row.department or role.effective[VIEW] == false then roles[#roles + 1] = role end
        end
    end
    local grants = MySQL.query.await([[SELECT role_id, citizenid, job_scope FROM blue_mdt_role_members
        WHERE citizenid IN (?) AND job_scope IS NULL]], { ids })
    local jobs = MySQL.query.await("SELECT citizenid, `group` AS job, grade FROM player_groups WHERE type = 'job' AND citizenid IN (?)", { ids })
    if not grants or not jobs then return nil, 'notice_unavailable' end
    for _, grant in ipairs(grants) do
        -- Only legacy NULL grants apply independently of employment. The
        -- directory already validates scoped assignments when it loads them.
        if grant.job_scope == nil then
            manual[grant.citizenid] = manual[grant.citizenid] or {}
            manual[grant.citizenid][grant.role_id] = true
        end
    end

    local function held(role, cid, job, grade)
        if manual[cid] and manual[cid][role.id] then return true end
        local owner = directory[role.department]
        local minimum = owner.jobs[job]
        if not minimum or grade < minimum then return false end
        if owner.roleBased then
            local scope = role.jobMembers and role.jobMembers[cid]
            return role.defaultRole or (scope and scope[job])
        end
        local grades = role.grades[job]
        return grades and grades[grade]
    end

    local function eligible(cid, job, grade)
        local minimum = dept.jobs[job]
        local belongs = minimum and grade >= minimum
        local granted, matches = dept.everyone and dept.everyone[VIEW], not row.role
        for _, role in ipairs(roles) do
            if held(role, cid, job, grade) then
                if role.effective[VIEW] == false then return false end
                belongs = true -- remaining roles are in the owning department
                if role.id == row.role then matches = true end
                if role.admin or role.effective[VIEW] == true then granted = true end
            end
        end
        return belongs and matches and granted or false
    end

    local qualifies, out = {}, {}
    for _, job in ipairs(jobs) do
        qualifies[job.citizenid] = qualifies[job.citizenid] or eligible(job.citizenid, job.job, job.grade)
    end
    for cid, person in pairs(members) do
        if qualifies[cid] or qualifies[cid] == nil and eligible(cid) then
            out[cid] = { citizenid = cid, name = person.name, callsign = person.callsign, member = true }
        end
    end
    return out
end

local RECEIPTS <const> = { all = true, read = true, unread = true, acknowledged = true, pending = true }
mdt.callback('bulletins.notices.receipts', { read = true, perm = 'bulletins.notices' }, function(a, data)
    local id, version = validate.id(data.id), validate.int(data.version, 1)
    local filter = validate.enum(data.filter or 'all', RECEIPTS)
    if not id or not version or not filter then return nil, 'bad_request' end
    local row = get(a, id, version)
    if not row or not row.can.track then return nil, 'no_permission' end
    local people, err = roster(row)
    if not people then return nil, err end
    local receipts = MySQL.query.await([[SELECT citizenid, name, UNIX_TIMESTAMP(read_at) AS readAt,
        UNIX_TIMESTAMP(acknowledged_at) AS acknowledgedAt FROM blue_mdt_bulletins_notice_receipts WHERE notice_id = ? AND version = ?]], { id, version })
    if not receipts then return nil, 'notice_unavailable' end
    if not manages(a, row.department) then return nil, 'no_permission' end
    for _, receipt in ipairs(receipts) do
        local person = people[receipt.citizenid]
        if person then
            person.readAt, person.acknowledgedAt = receipt.readAt, receipt.acknowledgedAt
        else
            receipt.member = false
            people[receipt.citizenid] = receipt
        end
    end
    local list, page = {}, validate.page(data, 25)
    local members, unread, pending, acknowledged = 0, 0, 0, 0
    for _, person in pairs(people) do
        local waiting = row.blocking and person.member and not person.acknowledgedAt
        if person.member then members = members + 1 end
        if not person.readAt then unread = unread + 1 end
        if waiting then pending = pending + 1 end
        if person.acknowledgedAt then acknowledged = acknowledged + 1 end
        if filter == 'all' or filter == 'read' and person.readAt or filter == 'unread' and not person.readAt
            or filter == 'acknowledged' and person.acknowledgedAt or filter == 'pending' and waiting then
            list[#list + 1] = person
        end
    end
    table.sort(list, function(x, y)
        if x.name == y.name then return x.citizenid < y.citizenid end
        return x.name < y.name
    end)
    local shown = {}
    for i = page.offset + 1, math.min(#list, page.offset + page.perPage) do shown[#shown + 1] = list[i] end
    local result = validate.pageResult(shown, #list, page)
    result.members, result.unread, result.read = members, unread, #receipts
    result.pending, result.acknowledged = pending, acknowledged
    return result
end)

return notices
