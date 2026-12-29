-- Resolve visibility before counting, filtering and paging. Neither totals nor searches
-- should reveal a hidden officer or the existence of somebody else's private follow-up.
local mdt = require 'server.mdt'
local policy = require 'modules.pd.policy'
local specialties = require 'modules.pd.specialties'
local employment = require 'modules.pd.employment'
local files = {}

local LATEST <const> = [[ FROM blue_mdt_pd_events e JOIN blue_mdt_pd_catalog c
        ON c.department_id = e.department_id AND c.department_type = e.department_type AND c.id = e.certificate_id
    WHERE e.department_id = ? AND e.department_type = ? AND NOT EXISTS (
        SELECT 1 FROM blue_mdt_pd_events newer WHERE newer.department_id = e.department_id
        AND newer.department_type = e.department_type AND newer.citizenid = e.citizenid
        AND newer.certificate_id = e.certificate_id AND newer.version > e.version
    )]]

local OPEN <const> = [[ FROM blue_mdt_pd_events e
    WHERE e.department_id = ? AND e.department_type = ? AND e.kind = 'training' AND e.result = 'followup' AND NOT EXISTS (
        SELECT 1 FROM blue_mdt_pd_events done WHERE done.department_id = e.department_id
        AND done.department_type = e.department_type AND done.followup_id = e.id
    )]]

function files.status(event, now)
    if event.kind == 'revoke' then return 'revoked' end
    if not event.expires_at then return 'active' end
    if event.expires_at <= now then return 'expired' end
    if event.expires_at <= now + 30 * 86400 then return 'due' end
    return 'active'
end

local function count(member, status)
    if status == 'active' or status == 'due' then member.active = member.active + 1 end
    if status == 'due' or status == 'expired' then member[status] = member[status] + 1 end
end

-- The dashboard only needs counts for the signed-in officer. Never select notes, names or a roster.
function files.mine(a, dept)
    local now = os.time()
    local counts = { expired = 0, due = 0, followup = 0 }
    local awards = MySQL.query.await('SELECT e.kind, e.expires_at' .. LATEST
        .. " AND e.citizenid = ? AND e.kind <> 'revoke' AND e.expires_at <= ?",
        { dept.id, dept.type, a.citizenid, now + 30 * 86400 })
    for _, award in ipairs(awards) do
        local status = files.status(award, now)
        counts[status] = counts[status] + 1
    end
    counts.followup = MySQL.scalar.await('SELECT COUNT(*)' .. OPEN .. ' AND e.citizenid = ?', { dept.id, dept.type, a.citizenid })
    local subject, err = policy.subject(a, dept, a.citizenid)
    if not subject then return nil, err end
    if not policy.current(a, dept) then return nil, 'no_permission' end
    return counts
end

function files.overview(a, dept, page, query, filter, certificate, target, rank, eligibleFor)
    local can = policy.capabilities(a, dept)
    local catalog = MySQL.query.await([[SELECT id, name, description, days, archived, version, specialty_ranks
        FROM blue_mdt_pd_catalog WHERE department_id = ? AND department_type = ? ORDER BY name, id]], { dept.id, dept.type })
    local certificates = {}
    for _, c in ipairs(catalog) do
        c.archived = mdt.validate.bool(c.archived)
        c.holders, c.due, c.expired = 0, 0, 0
        c.ranks, c.specialty_ranks, c.rankCounts, c.leads = specialties.read(c.specialty_ranks), nil, {}, {}
        for i = 1, #c.ranks do c.rankCounts[i] = 0 end
        certificates[c.id] = c
    end
    if (certificate or eligibleFor) and not certificates[certificate or eligibleFor] then return nil, 'not_found' end
    if rank and not certificates[certificate].ranks[rank] then return nil, 'bad_request' end
    if eligibleFor then
        if #certificates[eligibleFor].ranks == 0 then return nil, 'bad_request' end
        if certificates[eligibleFor].archived then return nil, 'archived' end
    end

    local awards = MySQL.query.await('SELECT e.citizenid, e.kind, e.certificate_id, e.expires_at, e.specialty_rank, e.version' .. LATEST,
        { dept.id, dept.type })
    local where, params = OPEN, { dept.id, dept.type }
    if not can.train and not can.manage then
        where, params[3] = where .. ' AND e.citizenid = ?', a.citizenid
    end
    local counts = MySQL.query.await('SELECT e.citizenid, COUNT(*) AS total' .. where .. ' GROUP BY e.citizenid', params)
    local people, err = policy.members(a, dept)
    if not people then return nil, err end
    local members, selected, own, now = {}, {}, {}, os.time()
    for cid, person in pairs(people) do members[cid] = policy.summary(person) end
    for _, award in ipairs(awards) do
        local member, c = members[award.citizenid], certificates[award.certificate_id]
        if award.citizenid == a.citizenid then own[award.certificate_id] = award end
        if eligibleFor == award.certificate_id and member then
            if award.kind == 'revoke' then member.awardVersion = award.version
            else selected[award.citizenid] = 'held' end
        end
        if member and c and award.kind ~= 'revoke' then
            local status = files.status(award, now)
            count(member, status)
            c.holders = c.holders + 1
            if status ~= 'active' then c[status] = c[status] + 1 end
            local level = award.specialty_rank
            if c.ranks[level] then c.rankCounts[level] = c.rankCounts[level] + 1 end
            if not c.archived and level == #c.ranks and status ~= 'expired' then
                c.leads[#c.leads + 1] = { citizenid = member.citizenid, name = member.name }
            end
            if c.id == certificate and (not rank or rank == level) then
                selected[award.citizenid] = status
                member.specialtyRank, member.specialtyTitle = level, c.ranks[level]
            end
        end
    end
    for _, c in ipairs(catalog) do
        c.rankLimit = specialties.limit(can, c.ranks, own[c.id], now)
        table.sort(c.leads, function(x, y) return x.name < y.name end)
    end
    if eligibleFor and certificates[eligibleFor].rankLimit == 0 then return nil, 'no_permission' end
    for _, entry in ipairs(counts) do
        local member = members[entry.citizenid]
        if member then member.followup = entry.total end
    end

    local summary = { members = 0, due = 0, expired = 0, followup = 0 }
    local matches, rows = {}, {}
    for cid, member in pairs(members) do
        summary.members = summary.members + 1
        for _, field in ipairs({ 'due', 'expired', 'followup' }) do summary[field] = summary[field] + member[field] end
        local haystack = table.concat({ cid, member.name, member.callsign or '', member.role or '', member.jobTitle or '' }, ' '):lower()
        if member.specialtyTitle then haystack = haystack .. ' ' .. member.specialtyTitle:lower() end
        local pass = filter == 'all' or member[filter] > 0
        if eligibleFor then
            pass = not selected[cid] and policy.canSupervise(a, dept, people[cid])
            member.awardVersion = member.awardVersion or 0
        end
        if certificate and (filter == 'due' or filter == 'expired') then pass = selected[cid] == filter end
        if pass and (not target or cid == target) and (not certificate or selected[cid]) and haystack:find(query, 1, true) then
            matches[#matches + 1] = member
        end
    end
    local seniority = dept.roleBased and 'grade' or 'rank'
    table.sort(matches, function(x, y)
        if x.specialtyRank ~= y.specialtyRank then return (x.specialtyRank or 0) > (y.specialtyRank or 0) end
        if x[seniority] ~= y[seniority] then return x[seniority] > y[seniority] end
        if x.name ~= y.name then return x.name < y.name end
        return x.citizenid < y.citizenid
    end)
    for i = page.offset + 1, math.min(#matches, page.offset + page.perPage) do
        local row = matches[i]
        if not mdt.can(a, 'officers.view', { type = 'officer', id = row.citizenid }) then return nil, 'stale' end
        policy.presence(dept, row)
        rows[#rows + 1] = row
    end
    if dept.type == 'police' then
        local rights = employment.rights(a, dept)
        can.hire = rights.hire
        can.employment = rights.hire or rights.grade or rights.fire
        can.pay = require('modules.pd.pay').allowed(a, dept)
    end
    if not policy.current(a, dept) then return nil, 'no_permission' end
    local result = mdt.validate.pageResult(rows, #matches, page)
    result.department = { id = dept.id, name = dept.name, short = dept.short }
    result.can, result.catalog, result.summary = can, catalog, summary
    return result
end

function files.file(a, dept, cid, page)
    local subject, err = policy.subject(a, dept, cid)
    if not subject then return nil, err end
    local permissions = policy.capabilities(a, dept)
    local private = policy.history(a, dept, cid)
    local awards = MySQL.query.await([[SELECT e.kind, e.certificate_id, e.version, e.expires_at,
        e.occurred_at, e.author, e.author_name, e.specialty_rank, e.specialty_title, c.name, c.specialty_ranks]]
        .. LATEST .. ' AND e.citizenid = ? ORDER BY c.name, c.id', { dept.id, dept.type, cid })
    local followups, history, total = {}, {}, 0
    if private then
        followups = MySQL.query.await('SELECT e.id, e.title, e.note, e.author, e.author_name, e.occurred_at'
            .. OPEN .. ' AND e.citizenid = ? ORDER BY e.id DESC', { dept.id, dept.type, cid })
        total = MySQL.scalar.await([[SELECT COUNT(*) FROM blue_mdt_pd_events
            WHERE department_id = ? AND department_type = ? AND citizenid = ?]], { dept.id, dept.type, cid })
        history = MySQL.query.await([[SELECT id, kind, title, result, note, occurred_at, author, author_name, expires_at,
            specialty_title, previous_title
            FROM blue_mdt_pd_events WHERE department_id = ? AND department_type = ? AND citizenid = ? ORDER BY id DESC LIMIT ? OFFSET ?]],
            { dept.id, dept.type, cid, page.perPage, page.offset })
    end
    local roles = policy.roles(dept, cid)
    -- Revalidate the subject and all credited staff together. An old author's name must not
    -- outlive their officer visibility or employment in this department.
    local ids, seen = { cid }, { [cid] = true }
    for _, list in ipairs({ awards, followups, history }) do
        for _, event in ipairs(list) do
            if not seen[event.author] then ids[#ids + 1] = event.author; seen[event.author] = true end
        end
    end
    local visible, why = policy.members(a, dept, ids)
    if not visible then return nil, why end
    if not visible[cid] then return nil, 'not_found' end
    if not policy.current(a, dept) then return nil, 'no_permission' end
    local member, now = policy.summary(visible[cid]), os.time()
    policy.presence(dept, member)
    local lower = policy.canSupervise(a, dept, visible[cid])
    local can = { certify = lower and permissions.certify, train = lower and permissions.train,
        assign = permissions.assign and cid ~= a.citizenid and (a.superadmin or member.rank < permissions.rank), history = private }
    if dept.type == 'police' then
        -- Employment checks the exact job the manager is working, which can
        -- differ from the job selected for a multi-job personnel file.
        can.employment = employment.canEdit(a, dept, visible[cid], roles)
        if not policy.current(a, dept) then return nil, 'no_permission' end
    end

    local function author(row) return visible[row.author] and row.author_name or 'Restricted' end
    local certificates, open, rows = {}, {}, {}
    for _, award in ipairs(awards) do
        local status = files.status(award, now)
        local rank = award.specialty_rank
        local title = rank and status ~= 'revoked' and specialties.read(award.specialty_ranks)[rank] or award.specialty_title
        count(member, status)
        certificates[#certificates + 1] = { certificate = award.certificate_id, name = award.name,
            specialtyRank = rank, specialtyTitle = title,
            status = status, at = award.occurred_at, expiresAt = award.expires_at, by = author(award), version = award.version }
    end
    for _, entry in ipairs(followups) do
        open[#open + 1] = { id = entry.id, title = entry.title, note = entry.note, at = entry.occurred_at, by = author(entry) }
    end
    member.followup = #open
    for _, entry in ipairs(history) do
        rows[#rows + 1] = { id = entry.id, kind = entry.kind, title = entry.title, result = entry.result,
            specialtyTitle = entry.specialty_title, previousTitle = entry.previous_title,
            note = entry.note, at = entry.occurred_at, by = author(entry), expiresAt = entry.expires_at }
    end
    return { member = member, can = can, roles = roles, roleBased = dept.roleBased == true, certificates = certificates, followups = open,
        history = mdt.validate.pageResult(rows, total, page) }
end

return files
