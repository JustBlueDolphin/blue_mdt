return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local CLASSES = shared.CLASSES
    local CURRENT = shared.CURRENT
    local chargeRows = shared.chargeRows

    ---A law version's text for the public: chips of non-public records are stripped by the foundation, and bill
    ---chips always (a bill is not law, so its title stays off the portal).
    local function publicLawHtml(html)
        return (mdt.docs.publicHtml(html or ''):gsub('<span data%-ref%-type="bill" data%-ref%-id="[^"]*"></span>', ''))
    end

    ---Public charge rows keep their law only when that law is public: the id, title and version of a sealed,
    ---restricted or tag-restricted law never reach the portal through its charges.
    local function publicLaws(rows)
        local ids, seen = {}, {}
        for _, row in ipairs(rows) do
            if row.lawId and not seen[row.lawId] then seen[row.lawId] = true; ids[#ids + 1] = row.lawId end
        end
        local public = #ids > 0 and mdt.publicIds('law', ids) or {}
        for _, row in ipairs(rows) do
            if not (row.lawId and public[row.lawId]) then row.lawId, row.lawTitle, row.version = nil, nil, nil end
        end
        return rows
    end

    -- Public reads (the civilian portal, and the MDT's own law pages). Only public, untagged-restricted laws.
    local PUBLIC_LAW <const> = [[JOIN blue_mdt_records pr ON pr.record_type = 'law' AND pr.record_id = l.id AND pr.visibility = 'public'
    AND NOT EXISTS (SELECT 1 FROM blue_mdt_record_tags prt JOIN blue_mdt_tags ptag ON ptag.id = prt.tag_id
        WHERE prt.record_type = 'law' AND prt.record_id = l.id AND ptag.acl IS NOT NULL)]]

    ---Current, pending and repealed state from a law's versions.
    local function lawState(versions, now)
        local current, pending
        for _, v in ipairs(versions) do
            if v.effectiveAt <= now then
                if not current or v.version > current.version then current = v end
            elseif not pending or v.effectiveAt < pending.effectiveAt then
                pending = v
            end
        end
        return {
            version = current and current.version or nil,
            status = not current and 'pending' or current.kind == 'repeal' and 'repealed' or 'active',
            pending = pending and { version = pending.version, kind = pending.kind, effectiveAt = pending.effectiveAt } or nil,
        }
    end

    mdt.callback('legislation.laws', { public = true, read = true, cost = 2, reason = 'Public endpoint; lists only public laws.' }, function(_, data)
        local page = validate.page(data, 25)
        local query = validate.text(data.query, 64, true) or ''
        local like = validate.like(query)
        local base = 'FROM blue_mdt_legislation_laws l ' .. PUBLIC_LAW .. " WHERE (? = '' OR l.title LIKE ?)"
        local total = MySQL.scalar.await('SELECT COUNT(*) ' .. base, { query, like }) or 0
        local rows = MySQL.query.await('SELECT l.id, l.title, UNIX_TIMESTAMP(l.updated_at) AS updatedAt ' .. base .. ' ORDER BY l.title LIMIT ? OFFSET ?', { query, like, page.perPage, page.offset }) or {}
        if #rows == 0 then return validate.pageResult({}, total, page) end

        local ids = {}
        for i, row in ipairs(rows) do ids[i] = row.id end
        local versions, counts = {}, {}
        for _, v in ipairs(MySQL.query.await('SELECT law_id, version, kind, UNIX_TIMESTAMP(effective_at) AS effectiveAt FROM blue_mdt_legislation_versions WHERE law_id IN (?)', { ids }) or {}) do
            versions[v.law_id] = versions[v.law_id] or {}
            table.insert(versions[v.law_id], v)
        end
        for _, c in ipairs(MySQL.query.await('SELECT c.law_id, COUNT(*) AS n FROM blue_mdt_legislation_charges c WHERE ' .. CURRENT .. ' AND c.law_id IN (?) GROUP BY c.law_id', { ids }) or {}) do
            counts[c.law_id] = c.n
        end

        local public = mdt.publicIds('law', ids)
        local out, now = {}, os.time()
        for _, row in ipairs(rows) do
            if public[row.id] then
                local state = lawState(versions[row.id] or {}, now)
                out[#out + 1] = { id = row.id, title = row.title, updatedAt = row.updatedAt, version = state.version, status = state.status, pending = state.pending, charges = counts[row.id] or 0 }
            end
        end
        return validate.pageResult(out, total, page)
    end)

    mdt.callback('legislation.law', { public = true, read = true, cost = 2, reason = 'Public endpoint; only a public law, its text with non-public chips stripped.' }, function(src, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        if not mdt.isPublic('law', id) then return nil, 'not_found' end

        local law = MySQL.single.await('SELECT id, title FROM blue_mdt_legislation_laws WHERE id = ?', { id })
        if not law then return nil, 'not_found' end

        local versions = MySQL.query.await([[SELECT version, kind, bill_id, title, html, UNIX_TIMESTAMP(effective_at) AS effectiveAt,
        UNIX_TIMESTAMP(enacted_at) AS enactedAt, enacted_name AS enactedBy FROM blue_mdt_legislation_versions WHERE law_id = ? ORDER BY version DESC LIMIT 100]], { id }) or {}
        local charges = chargeRows(id, false)

        for _, v in ipairs(versions) do
            v.html = publicLawHtml(v.html)
            -- The bill behind a version is internal: only viewers who may open it get its id.
            if v.bill_id and mdt.can(src, 'bills.view', { type = 'bill', id = v.bill_id }, { silent = true }) then v.billId = v.bill_id end
            v.bill_id = nil
        end

        if not mdt.isPublic('law', id) then return nil, 'not_found' end
        local state = lawState(versions, os.time())
        return {
            id = law.id, title = law.title, versions = versions, charges = charges,
            version = state.version, status = state.status, pending = state.pending,
            can = { amend = (mdt.can(src, 'bills.create', nil, { silent = true })) },
        }
    end)

    mdt.callback('legislation.charges', { public = true, read = true, cost = 2, reason = 'Public endpoint; the penal code is public data.' }, function(_, data)
        local page = validate.page(data, 50)
        local query = validate.text(data.query, 64, true) or ''
        local class = validate.enum(data.class, CLASSES) or ''
        local like = validate.like(query)
        -- 'upcoming': rows enacted with a later effective date; otherwise what is in force now.
        local scope = data.scope == 'upcoming' and 'c.effective_at > NOW()' or CURRENT
        local base = ' FROM blue_mdt_legislation_charges c LEFT JOIN blue_mdt_legislation_laws l ON l.id = c.law_id WHERE ' .. scope
            .. " AND (? = '' OR c.code LIKE ? OR c.title LIKE ? OR c.description LIKE ?) AND (? = '' OR c.class = ?)"
        local params = { query, like, like, like, class, class }
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        local paged = { table.unpack(params) }
        paged[#paged + 1], paged[#paged + 2] = page.perPage, page.offset
        local rows = MySQL.query.await([[SELECT c.id, c.code, c.title, c.class, c.fine, c.jail_months AS jail, c.points, c.description, c.law_id AS lawId,
        c.law_version AS version, l.title AS lawTitle, UNIX_TIMESTAMP(c.effective_at) AS effectiveAt, UNIX_TIMESTAMP(c.repealed_at) AS repealedAt]]
            .. base .. ' ORDER BY c.code LIMIT ? OFFSET ?', paged) or {}
        local counts = {}
        for _, row in ipairs(MySQL.query.await('SELECT c.class, COUNT(*) AS n FROM blue_mdt_legislation_charges c WHERE ' .. scope .. ' GROUP BY c.class', {}) or {}) do
            counts[row.class] = row.n
        end
        local result = validate.pageResult(publicLaws(rows), total, page)
        result.counts = counts
        return result
    end)

    -- One charge by id (chips open the penal code on it), current or not.
    mdt.callback('legislation.charge', { public = true, read = true, reason = 'Public endpoint; the penal code is public data.' }, function(_, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local row = MySQL.single.await([[SELECT c.id, c.code, c.title, c.class, c.fine, c.jail_months AS jail, c.points, c.description, c.law_id AS lawId,
        c.law_version AS version, l.title AS lawTitle, UNIX_TIMESTAMP(c.effective_at) AS effectiveAt, UNIX_TIMESTAMP(c.repealed_at) AS repealedAt
        FROM blue_mdt_legislation_charges c LEFT JOIN blue_mdt_legislation_laws l ON l.id = c.law_id WHERE c.id = ?]], { id })
        if not row then return nil, 'not_found' end
        return publicLaws({ row })[1]
    end)

    shared.lawState = lawState
end
