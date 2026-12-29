local mdt = require 'server.mdt'
local provide = require('modules.dashboard.work').provide

-- Only ordinary, persisted record types use this helper. Table names and expressions are constants.
local function rows(source, where, order, values, note)
    return function(a, since, view, kind, action)
        local policy, params = mdt.sqlFilter(a, view, kind, 'r')
        local args = { kind }
        for _, value in ipairs(values and values(a, since) or {}) do args[#args + 1] = value end
        for _, value in ipairs(params) do args[#args + 1] = value end
        if action then
            local allowed, bindings = mdt.sqlFilter(a, action, kind, 'r')
            policy = policy .. ' AND ' .. allowed
            for _, value in ipairs(bindings) do args[#args + 1] = value end
        end
        -- qbx-lint: disable-next-line security/sql-concatenation
        local sql = ('SELECT x.id, %s AS note FROM %s x JOIN blue_mdt_records r ON r.record_type = ? AND r.record_id = x.id WHERE (%s) AND %s ORDER BY %s LIMIT 6')
            :format(note or 'NULL', source, where, policy, order)
        return MySQL.query.await(sql, args)
    end
end

local function me(a) return { a.citizenid } end
local function boundary(_, since) return { since } end
local recent <const> = 'x.updated_at DESC'

-- Include older, still actionable warrants even when the officer has just signed on.
provide('people', 'Open warrants', 'warrant', rows('blue_mdt_people_warrants',
    "x.status = 'open' AND x.expires_at > NOW()",
    'COALESCE(x.decided_at, x.created_at) DESC, x.id DESC', nil, "'Open'"))
-- Warrants an officer asked for. A judge sees those of every department they may read, others only their own department's.
provide('people', 'Warrants to sign', 'warrant', function(a, _, view, kind)
    local policy, params = mdt.sqlFilter(a, view, kind, 'r')
    table.insert(params, 1, kind)
    if not mdt.access.heldBy(a, 'warrants.create', { doj = true }) then
        local allowed, bindings = mdt.sqlFilter(a, 'warrants.create', kind, 'r')
        policy = policy .. ' AND ' .. allowed
        for _, value in ipairs(bindings) do params[#params + 1] = value end
    end
    params[#params + 1] = a.citizenid
    -- qbx-lint: disable-next-line security/sql-concatenation
    return MySQL.query.await([[SELECT x.id, CONCAT('Requested by ', x.asked_name) AS note
        FROM blue_mdt_people_warrants x JOIN blue_mdt_records r ON r.record_type = ? AND r.record_id = x.id
        WHERE x.status = 'requested' AND ]] .. policy .. ' AND x.request_actor <> ? ORDER BY x.created_at LIMIT 6', params)
end)
-- Resolve the workflow only when the optional records module is enabled. The department that
-- owns the report determines its label, even when another department is viewing the dashboard.
local function reportRows(approval)
    local query
    return function(...)
        if not query then
            local state = require('modules.records.common').reportStatusSQL
            if approval then
                query = rows('blue_mdt_reports', "x.status = 'submitted' AND (" .. state ..
                    ") = 'submitted' AND x.author <> ?", 'x.submitted_at', me)
            else
                query = rows('blue_mdt_reports', "x.author = ? AND x.status IN ('draft','returned','submitted')",
                    recent, me, "CONCAT('#', x.number, ', ', " .. state .. ")")
            end
        end
        return query(...)
    end
end
provide('records', 'My reports', 'report', reportRows(false))
provide('records', 'My cases', 'case', rows('blue_mdt_cases', [[x.status <> 'closed' AND (x.author = ? OR EXISTS (
    SELECT 1 FROM blue_mdt_cases_officers o WHERE o.case_id = x.id AND o.citizenid = ?))]], recent,
    function(a) return { a.citizenid, a.citizenid } end, "CONCAT('#', x.number, ', ', x.status)"))
provide('courts', 'Hearings today', 'hearing', rows('blue_mdt_courts_hearings',
    "x.status = 'scheduled' AND x.starts_at >= CURRENT_DATE AND x.starts_at < CURRENT_DATE + INTERVAL 1 DAY",
    'x.starts_at', nil, "CONCAT(DATE_FORMAT(x.starts_at, '%H:%i'), ', ', COALESCE(x.courtroom, x.kind))"))
provide('records', 'For my approval', 'report', reportRows(true), 'reports.approve')
-- What any department filed, for a judge. Their own filings wait for somebody else.
local rulings = rows('blue_mdt_courts_docs', [[x.status IN ('filed', 'pending') AND x.kind IN ('complaint', 'charge', 'motion', 'subpoena', 'other')
    AND COALESCE(x.filed_by, '') <> ?]], 'x.created_at', me, "CONCAT(UPPER(LEFT(x.kind, 1)), SUBSTRING(x.kind, 2), ', filed by ', COALESCE(x.filed_name, 'unknown'))")
provide('courts', 'Awaiting a ruling', 'court_doc', function(a, ...)
    return mdt.access.heldBy(a, 'court.rule', { doj = true }) and rulings(a, ...) or {}
end)
provide('legislation', 'For my vote', 'bill', rows('blue_mdt_legislation_bills',
    [[x.status = 'vote' AND x.vote_deadline > NOW() AND JSON_CONTAINS(x.electorate, JSON_QUOTE(?))
    AND NOT EXISTS (SELECT 1 FROM blue_mdt_legislation_votes v WHERE v.bill_id = x.id AND v.citizenid = ?)]],
    'x.vote_deadline', function(a) return { a.citizenid, a.citizenid } end), 'bills.vote')
provide('legislation', 'For my signature', 'bill', rows('blue_mdt_legislation_bills',
    "x.status = 'passed'", 'x.decided_at'), 'bills.enact')
-- What came of my own requests, for a week.
provide('people', 'My warrants', 'warrant', rows('blue_mdt_people_warrants',
    "x.request_actor = ? AND (x.status IN ('requested', 'denied') OR x.status = 'open' AND x.decided_at IS NOT NULL) AND COALESCE(x.decided_at, x.created_at) > NOW() - INTERVAL 7 DAY",
    'x.created_at DESC', me, "ELT(FIELD(x.status, 'requested', 'denied', 'open'), 'Waits for a judge', 'Refused', 'Signed')"))
provide('vehicles', 'New BOLOs', 'bolo', rows('blue_mdt_vehicles_entries',
    "x.kind = 'bolo' AND x.status = 'open' AND x.created_at >= FROM_UNIXTIME(?)", 'x.created_at DESC', boundary))
provide('bulletins', 'Unread bulletins', 'bulletin', rows('blue_mdt_bulletins',
    [[(x.expires_at IS NULL OR x.expires_at > NOW()) AND NOT EXISTS (SELECT 1 FROM blue_mdt_dashboard_seen s
    WHERE s.kind = 'bulletin' AND s.record_id = x.id AND s.citizenid = ? AND s.marker >= UNIX_TIMESTAMP(x.updated_at))]],
    'x.pinned DESC, x.created_at DESC', me))
provide('bulletins', 'Unread SOPs', 'sop', rows('blue_mdt_bulletins_sops',
    [[x.version > 0 AND NOT EXISTS (SELECT 1 FROM blue_mdt_dashboard_seen s WHERE s.kind = 'sop'
    AND s.record_id = x.id AND s.citizenid = ? AND s.marker >= x.version)]], 'x.released_at DESC', me))
provide('bulletins', 'To acknowledge', 'sop', rows('blue_mdt_bulletins_sops',
    [[x.version > 0 AND x.require_ack = 1 AND NOT EXISTS (SELECT 1 FROM blue_mdt_bulletins_sop_acks k
    WHERE k.sop_id = x.id AND k.version = x.version AND k.citizenid = ?)]], 'x.released_at DESC', me))
