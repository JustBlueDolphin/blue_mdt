-- A report has at most one sentence and one warrant per suspect, even when
-- two different officers submit it. Standalone forms keep their request keys.
local mdt = require 'server.mdt'
local v = mdt.validate
local serial = require 'server.core.serial'
local booking = {}

local function authorised(a, link)
    return mdt.can(a, 'reports.view', { type = 'report', id = link.report })
        and mdt.can(a, 'people.view', { type = 'person', id = link.cid })
end

local function sourceRows(a, link)
    if not authorised(a, link) then return nil, 'no_permission' end
    local rows = MySQL.query.await([[SELECT c.id,c.charge_id AS chargeId,c.count,c.fine,c.jail_months AS jail,c.points,c.class
        FROM blue_mdt_reports_charges c JOIN blue_mdt_reports_people p
        ON p.report_id=c.report_id AND p.citizenid=c.citizenid AND p.role='suspect'
        WHERE c.report_id=? AND c.citizenid=? ORDER BY c.id LIMIT 61]], { link.report, link.cid })
    if not rows or #rows < 1 or #rows > 60 or not authorised(a, link) then return nil, 'no_permission' end
    local ids, counts, proof = {}, {}, {}
    for i, row in ipairs(rows) do
        local id, count = v.id(row.chargeId), v.int(row.count, 1, 99)
        if not id or not count then return nil, 'bad_request' end
        if not counts[id] then ids[#ids+1] = id end
        counts[id] = (counts[id] or 0) + count
        proof[i] = tostring(row.id) .. ':' .. count
    end
    return { ids = ids, counts = counts, rows = rows, proof = table.concat(proof, ',') }
end

local function read(a, link)
    local source, err = sourceRows(a, link)
    if not source then return nil, err end
    if source.proof ~= link.proof then return nil, 'stale' end
    return source
end

-- An arrest reuses the original booking key. Never copy a changed set of
-- charges to another report or silently serve a warrant against a new charge.
function booking.matchesWarrant(a, row)
    local source, err = sourceRows(a, { report = row.report_id, cid = row.citizenid })
    if not source then return false, err end
    local copies = v.json(row.charges, {})
    if type(copies) ~= 'table' or #copies ~= #source.ids then return false, 'stale' end
    local byId = {}
    for _, c in ipairs(copies) do
        if type(c) ~= 'table' or source.counts[c.id] ~= (c.count or 1) then return false, 'stale' end
        byId[c.id] = c
    end
    for _, line in ipairs(source.rows) do
        local c = byId[line.chargeId]
        if not c or c.fine ~= line.fine or c.jail_months ~= line.jail or c.points ~= line.points
            or c.class ~= line.class then return false, 'stale' end
    end
    return true
end

function booking.run(a, data, kind, fn)
    if data.report == nil then return fn(nil) end
    local id, cid = v.id(data.report), v.citizenid(data.id)
    if not id or not cid or not mdt.loaded('records') or type(data.proof) ~= 'string' or #data.proof > 1500 then
        return nil, 'bad_request'
    end
    local link = { report = id, cid = cid, proof = data.proof }
    return serial('people:booking:' .. kind .. ':' .. id .. ':' .. cid, function()
        if not authorised(a, link) then return nil, 'no_permission' end
        local sql = kind == 'sentence' and 'SELECT * FROM blue_mdt_people_sentences WHERE report_id=? AND citizenid=?'
            or 'SELECT id,status FROM blue_mdt_people_warrants WHERE report_id=? AND citizenid=?'
        local prior = MySQL.single.await(sql, { id, cid })
        if prior then
            if not authorised(a, link) or not mdt.can(a, kind .. 's.view', { type = kind, id = prior.id }) then return nil, 'no_permission' end
            return { id = prior.id, kind = kind, status = prior.status, fine = prior.fine, fine_status = prior.fine_status,
                jail_months = prior.jail_months, jail_status = prior.jail_status }
        end
        local source, err = read(a, link)
        if not source then return nil, err end
        link.source = source
        return fn(link)
    end)
end

function booking.create(a, kind, id, statements, link, check, action, reviewed)
    local function guard(live)
        if link then
            local source, err = read(live, link)
            if not source then return false, err end
        end
        if check then return check(live) end
        return true
    end
    local function create()
        return mdt.records.create(a, kind, id, statements, { action = action, check = guard })
    end
    if not link and not reviewed then return create() end
    local locks = { { kind, id } }
    if link then
        locks[#locks + 1] = { 'report', link.report }
        locks[#locks + 1] = { 'person', link.cid }
    end
    -- A settings change cannot slip between the last version check and INSERT.
    if reviewed then locks[#locks + 1] = { 'people_settings', 'negotiations' } end
    return mdt.records.lockMany(locks, create)
end

-- Never use the report's visibility as a proxy for a sentence or warrant.
function booking.summary(a, report)
    local out = {}
    if not mdt.can(a, 'people.view') then return out end
    for _, kind in ipairs({ 'sentence', 'warrant' }) do
        local perm = kind .. 's.view'
        if mdt.can(a, perm) then
            local sql = kind == 'sentence' and [[SELECT id,citizenid,fine,fine_status,jail_months,jail_status
                FROM blue_mdt_people_sentences WHERE report_id=? LIMIT 40]]
                or [[SELECT id,citizenid,IF(status='open' AND expires_at<=NOW(),'expired',status) status
                FROM blue_mdt_people_warrants WHERE report_id=? LIMIT 40]]
            local rows = MySQL.query.await(sql, { report }) or {}
            for _, row in ipairs(mdt.filter(a, perm, kind, rows)) do
                if mdt.can(a, 'people.view', { type = 'person', id = row.citizenid }) then
                    if kind == 'sentence' then
                        row.canJail = mdt.can(a, 'sentences.jail', { type = kind, id = row.id }, { silent = true })
                    end
                    out[row.citizenid] = out[row.citizenid] or {}
                    out[row.citizenid][kind] = row
                end
            end
        end
    end
    return out
end

-- The client names only the defendant and the filing or hearing. Read the
-- actual party and links together so local edits cannot add an option.
local function courtSource(a, data, cid)
    local hearing = data.hearing ~= nil
    local id = v.id(hearing and data.hearing or data.doc)
    if not id or hearing and data.doc ~= nil then return nil, 'bad_request' end
    if not mdt.loaded('courts') then return nil, 'integration_unavailable' end
    local kind, perm = hearing and 'hearing' or 'court_doc', hearing and 'hearings.view' or 'court.view'
    if not mdt.can(a, perm, { type = kind, id = id }) then return nil, 'no_permission' end
    local source = MySQL.single.await(hearing and [[SELECT h.id AS hearing,d.id,d.links FROM blue_mdt_courts_hearings h
        JOIN blue_mdt_courts_parties p ON p.record_type='hearing' AND p.record_id=h.id
        LEFT JOIN blue_mdt_courts_docs d ON d.id=h.doc_id
        WHERE h.id=? AND p.citizenid=? AND p.role='defendant']]
        or [[SELECT d.id,d.links FROM blue_mdt_courts_docs d
        JOIN blue_mdt_courts_parties p ON p.record_type='court_doc' AND p.record_id=d.id
        WHERE d.id=? AND p.citizenid=? AND p.role='defendant']], { id, cid })
    if not source then return nil, 'stale' end
    if hearing and (not source.id or not mdt.can(a, 'court.view', { type = 'court_doc', id = source.id })) then return {} end
    return source
end

function booking.sentenceOptions(a, data, mayCreate)
    local cid = v.citizenid(data.citizenid)
    if not cid then return nil, 'bad_request' end
    if not mdt.can(a, 'people.view', { type = 'person', id = cid }) then return nil, 'no_permission' end
    local create = mayCreate(a, 'sentences.create', { silent = true })
    local view = mdt.can(a, 'sentences.view')
    if not create and not view then return nil, 'no_permission' end
    local source, why = courtSource(a, data, cid)
    if not source then return nil, why end
    local links = source.links == nil and {} or v.json(source.links, nil)
    if type(links) ~= 'table' or #links > 20 then return nil, 'server_error' end
    local reportIds, sentenceIds = {}, {}
    local seeReports = mdt.loaded('records') and mdt.can(a, 'reports.view')
    for _, link in ipairs(links) do
        local id = type(link) == 'table' and v.id(link.id)
        if id and link.type == 'report' and seeReports then reportIds[#reportIds+1] = id end
        if id and link.type == 'sentence' and view then sentenceIds[#sentenceIds+1] = id end
    end

    local reports, unbooked = {}, {}
    if #reportIds > 0 then
        -- A hidden or expunged booking still occupies its unique key. Do not
        -- offer a second sentence or disclose why that report is unavailable.
        local rows = MySQL.query.await([[SELECT r.id,r.number,r.title,s.id AS sentence FROM blue_mdt_reports r
            LEFT JOIN blue_mdt_people_sentences s ON s.report_id=r.id AND s.citizenid=?
            WHERE r.id IN (?) ORDER BY r.number]], { cid, reportIds })
        if not rows then return nil, 'server_error' end
        for _, row in ipairs(mdt.filter(a, 'reports.view', 'report', rows)) do
            local option = { report = row.id, label = '#' .. row.number .. ' ' .. row.title, sentence = row.sentence }
            reports[#reports+1] = option
            if row.sentence then
                if view then sentenceIds[#sentenceIds+1] = row.sentence end
            elseif create then
                unbooked[#unbooked+1] = row.id
            end
        end
    end
    local lines = {}
    if #unbooked > 0 then
        local rows = MySQL.query.await([[SELECT c.report_id,c.id,c.citizenid,c.charge_id AS chargeId,c.code,c.title,c.class,
            c.fine,c.jail_months AS jail,c.points,c.count FROM blue_mdt_reports_charges c
            JOIN blue_mdt_reports_people p ON p.report_id=c.report_id AND p.citizenid=c.citizenid AND p.role='suspect'
            WHERE c.report_id IN (?) AND c.citizenid=? ORDER BY c.id]], { unbooked, cid })
        if not rows then return nil, 'server_error' end
        for _, row in ipairs(rows) do
            local id = row.report_id
            row.report_id = nil
            lines[id] = lines[id] or {}
            table.insert(lines[id], row)
        end
    end
    local sentences, visible = {}, {}
    if #sentenceIds > 0 then
        local rows = MySQL.query.await([[SELECT id,title FROM blue_mdt_people_sentences
            WHERE citizenid=? AND id IN (?) AND expunged_at IS NULL ORDER BY id]], { cid, sentenceIds })
        if not rows then return nil, 'server_error' end
        sentences = mdt.filter(a, 'sentences.view', 'sentence', rows)
        for _, row in ipairs(sentences) do visible[row.id] = true end
    end
    -- Prefer the report label when a sentence is also linked directly.
    local options = {}
    for _, option in ipairs(reports) do
        option.lines = lines[option.report]
        if option.sentence and visible[option.sentence] then
            options[#options+1] = option
            visible[option.sentence] = nil
        elseif option.lines and #option.lines <= 60 then
            options[#options+1] = option
        end
    end
    for _, row in ipairs(sentences) do
        if visible[row.id] then options[#options+1] = { sentence = row.id, label = row.title } end
    end
    return { doc = source.id, options = options, count = #options, canRecord = create }
end

return booking
