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

local function read(a, link)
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
    if table.concat(proof, ',') ~= link.proof then return nil, 'stale' end
    return { ids = ids, counts = counts, rows = rows }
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

return booking
