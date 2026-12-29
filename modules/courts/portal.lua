return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local DOC_KINDS = shared.DOC_KINDS
    local partiesOf = shared.partiesOf
    local loadDoc = shared.loadDoc
    local loadHearing = shared.loadHearing

    -- Public portal: public, untagged-restricted records only; the same predicate for page and count.
    local PUBLIC_DOC <const> = [[JOIN blue_mdt_records pr ON pr.record_type = 'court_doc' AND pr.record_id = d.id AND pr.visibility = 'public'
    AND d.status <> 'draft'
    AND NOT EXISTS (SELECT 1 FROM blue_mdt_record_tags prt JOIN blue_mdt_tags ptag ON ptag.id = prt.tag_id
        WHERE prt.record_type = 'court_doc' AND prt.record_id = d.id AND ptag.acl IS NOT NULL)]]
    local PUBLIC_HEARING <const> = [[JOIN blue_mdt_records pr ON pr.record_type = 'hearing' AND pr.record_id = h.id AND pr.visibility = 'public'
    AND NOT EXISTS (SELECT 1 FROM blue_mdt_record_tags prt JOIN blue_mdt_tags ptag ON ptag.id = prt.tag_id
        WHERE prt.record_type = 'hearing' AND prt.record_id = h.id AND ptag.acl IS NOT NULL)]]

    local function keepPublic(recordType, rows)
        if #rows == 0 then return rows end
        local ids = {}
        for i, row in ipairs(rows) do ids[i] = row.id end
        local public = mdt.publicIds(recordType, ids)
        local out = {}
        for _, row in ipairs(rows) do if public[row.id] then out[#out + 1] = row end end
        return out
    end

    -- A party may receive a hearing time without permission to see the hearing.
    mdt.callback('courts.myNotices', { public = true, read = true, reason = 'Only unprotected hearing times for this character, without links.' }, function(src)
        local a = mdt.actor(src)
        if not a then return nil, 'no_access' end
        local rows = mdt.notify.pending(a.citizenid, 'hearing')
        if not mdt.current(a) then return nil, 'session_changed' end
        return rows
    end)

    mdt.callback('courts.readNotice', { public = true, reason = 'Marks one unprotected hearing notice of the current character read.' }, function(src, data)
        local a, id = mdt.actor(src), validate.int(data.id, 1)
        if not a or not id then return nil, 'bad_request' end
        mdt.notify.acknowledge(a.citizenid, 'hearing', id)
        return true
    end)

    mdt.callback('courts.publicDocket', { public = true, read = true, cost = 2, reason = 'Public endpoint; only hearings on the public docket.' }, function(_, data)
        local now = os.time()
        local from = validate.int(data.from, now - 366 * 86400, now + 366 * 86400) or (now - 3600)
        local days = validate.int(data.days, 1, 31) or 14
        local page = validate.page(data, 50)
        local query = validate.text(data.query, 64, true) or ''
        local like = validate.like(query)
        local base = ' FROM blue_mdt_courts_hearings h ' .. PUBLIC_HEARING .. [[ WHERE h.starts_at >= FROM_UNIXTIME(?) AND h.starts_at < FROM_UNIXTIME(?)
        AND (? = '' OR h.title LIKE ? OR h.case_no LIKE ? OR h.courtroom LIKE ?)]]
        local params = { from, from + days * 86400, query, like, like, like }
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        params[#params + 1], params[#params + 2] = page.perPage, page.offset
        local rows = MySQL.query.await([[SELECT h.id, h.kind, h.title, h.case_no AS caseNo, UNIX_TIMESTAMP(h.starts_at) AS startsAt, h.duration, h.courtroom,
        h.judge_name AS judge, h.status]] .. base .. ' ORDER BY h.starts_at LIMIT ? OFFSET ?', params) or {}
        return validate.pageResult(keepPublic('hearing', rows), total, page)
    end)

    mdt.callback('courts.publicDocs', { public = true, read = true, cost = 2, reason = 'Public endpoint; only public court documents.' }, function(_, data)
        local page = validate.page(data, 25)
        local query = validate.text(data.query, 64, true) or ''
        local like = validate.like(query)
        local kind = validate.enum(data.kind, DOC_KINDS) or ''
        local base = ' FROM blue_mdt_courts_docs d ' .. PUBLIC_DOC .. " WHERE (? = '' OR d.title LIKE ? OR d.id LIKE ? OR d.case_no LIKE ?) AND (? = '' OR d.kind = ?)"
        local params = { query, like, like, like, kind, kind }
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        params[#params + 1], params[#params + 2] = page.perPage, page.offset
        local rows = MySQL.query.await('SELECT d.id, d.kind, d.title, d.status, d.case_no AS caseNo, UNIX_TIMESTAMP(d.created_at) AS createdAt' .. base .. ' ORDER BY d.created_at DESC LIMIT ? OFFSET ?', params) or {}
        return validate.pageResult(keepPublic('court_doc', rows), total, page)
    end)

    mdt.callback('courts.publicDoc', { public = true, read = true, cost = 2, reason = 'Public endpoint; one public court document with only public links.' }, function(_, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        if not mdt.isPublic('court_doc', id) then return nil, 'not_found' end
        local doc = loadDoc(id)
        if not doc then return nil, 'not_found' end
        local parties = {}
        for _, p in ipairs(partiesOf('court_doc', id)) do parties[#parties + 1] = { name = p.name, role = p.role } end
        local byType = {}
        for _, l in ipairs(validate.json(doc.links, {})) do
            byType[l.type] = byType[l.type] or {}
            table.insert(byType[l.type], l.id)
        end
        local links = {}
        for recordType, ids in pairs(byType) do
            if mdt.records.type(recordType) then
                for publicId in pairs(mdt.publicIds(recordType, ids)) do links[#links + 1] = { type = recordType, id = publicId } end
            end
        end
        local hearings = MySQL.query.await('SELECT h.id, h.kind, h.title, UNIX_TIMESTAMP(h.starts_at) AS startsAt, h.courtroom, h.status FROM blue_mdt_courts_hearings h ' .. PUBLIC_HEARING .. ' WHERE h.doc_id = ? ORDER BY h.starts_at LIMIT 20', { id }) or {}
        hearings = keepPublic('hearing', hearings)
        if not mdt.isPublic('court_doc', id) then return nil, 'not_found' end
        return {
            id = doc.id, kind = doc.kind, title = doc.title, status = doc.status, caseNo = doc.case_no, createdAt = doc.createdAt, updatedAt = doc.updatedAt,
            parties = parties, links = links, attachments = validate.json(doc.attachments, {}), hearings = hearings,
        }
    end)

    -- One public hearing (a docket entry): where the public chips and links to a hearing open in the portal.
    mdt.callback('courts.publicHearing', { public = true, read = true, reason = 'Public endpoint; one hearing on the public docket, its document only when public.' }, function(_, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        if not mdt.isPublic('hearing', id) then return nil, 'not_found' end
        local h = loadHearing(id)
        if not h then return nil, 'not_found' end
        local docId = h.doc_id and mdt.isPublic('court_doc', h.doc_id) and h.doc_id or nil
        if not mdt.isPublic('hearing', id) then return nil, 'not_found' end
        return {
            id = h.id, kind = h.kind, title = h.title, caseNo = h.case_no, startsAt = h.startsAt, duration = h.duration, courtroom = h.courtroom,
            judge = h.judge_name, status = h.status, docId = docId,
        }
    end)
end
