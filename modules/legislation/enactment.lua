return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local SILENT = shared.SILENT
    local newId = shared.newId
    local cleanCharges = shared.cleanCharges
    local takenCode = shared.takenCode
    local codesOf = shared.codesOf
    local loadBill = shared.loadBill
    local changed = shared.changed

    -- Enactments run one at a time, across every bill and law: the claim of a passed bill, the next version of
    -- its law, the charges it replaces and the codes it reserves are read and written in one turn.
    local enactTail
    local function oneAtATime(fn)
        local previous = enactTail
        local done = promise.new()
        enactTail = done
        if previous then Citizen.Await(previous) end
        local result = table.pack(pcall(fn))
        if enactTail == done then enactTail = nil end
        done:resolve(true)
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    ---Charge rows for a new law version: unchanged live rows are kept (they keep their id and creating version),
    ---changed or removed rows are repealed at the effective time, new or changed charges get new rows. A new row's
    ---id is `<law>.<version>.<position in the bill>`: unique however similar two codes are.
    ---@return table[] statements
    ---@return integer kept
    local function chargeStatements(lawId, version, effective, live, charges)
        local wanted, statements, kept = {}, {}, 0
        for _, c in ipairs(charges) do wanted[c.code] = c end
        local keep = {}
        for _, row in ipairs(live) do
            local c = wanted[row.code]
            if c and not keep[c.code] and c.title == row.title and c.class == row.class and c.fine == row.fine and c.jail == row.jail
                and c.points == row.points and (c.description or nil) == (row.description or nil) then
                keep[c.code] = true
                kept = kept + 1
            else
                statements[#statements + 1] = { query = 'UPDATE blue_mdt_legislation_charges SET repealed_at = FROM_UNIXTIME(?) WHERE id = ? AND repealed_at IS NULL', values = { effective, row.id } }
            end
        end
        for i, c in ipairs(charges) do
            if not keep[c.code] then
                statements[#statements + 1] = {
                    query = [[INSERT INTO blue_mdt_legislation_charges (id, code, title, class, fine, jail_months, points, description, law_id, law_version, effective_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, FROM_UNIXTIME(?))]],
                    values = { ('%s.%d.%d'):format(lawId, version, i), c.code, c.title, c.class, c.fine, c.jail, c.points, c.description, lawId, version, effective },
                }
            end
        end
        return statements, kept
    end


    local function enact(a, id, data)
        local now = os.time()
        local effective = now
        if data.effectiveAt ~= nil then
            effective = validate.int(data.effectiveAt, now - 600, now + 366 * 86400)
            if not effective then return nil, 'bad_effective' end
            if effective < now then effective = now end
        end
        local target = { type = 'bill', id = id }
        if not mdt.can(a, 'bills.enact', target) or not mdt.access.heldBy(a, 'bills.enact', shared.COURT) then return nil, 'no_permission' end

        return oneAtATime(function()
            -- Read inside the turn: a bill another request enacted meanwhile is no longer passed.
            local bill = loadBill(id)
            if not bill then return nil, 'not_found' end
            if bill.status ~= 'passed' then return nil, 'bad_status' end
            local charges, err = cleanCharges(validate.json(bill.charges, {}))
            if not charges then return nil, err end
            if bill.kind == 'repeal' then charges = {} end
            local lawId = bill.kind == 'new' and newId('LAW') or bill.law_id
            if not lawId then return nil, 'bad_request' end
            if takenCode(codesOf(charges), lawId, effective) then return nil, 'code_taken' end

            -- Under the law's lock, right before its transaction: the bill is still passed and the actor may
            -- still enact it. The bill update in the same transaction and the one-version-per-bill index back it up.
            local function stillPassed(actor)
                if MySQL.scalar.await('SELECT status FROM blue_mdt_legislation_bills WHERE id = ?', { id }) ~= 'passed' then return false, 'bad_status' end
                if not mdt.can(actor, 'bills.enact', target, SILENT) or not mdt.access.heldBy(actor, 'bills.enact', shared.COURT) then return false, 'no_permission' end
                return true
            end

            local function statements(version, live, title)
                local out = {}
                if bill.kind == 'new' then
                    out[1] = { query = 'INSERT INTO blue_mdt_legislation_laws (id, title) VALUES (?, ?)', values = { lawId, bill.title } }
                else
                    out[1] = { query = 'UPDATE blue_mdt_legislation_laws SET updated_at = NOW() WHERE id = ?', values = { lawId } }
                end
                out[#out + 1] = {
                    query = [[INSERT INTO blue_mdt_legislation_versions (law_id, version, kind, bill_id, title, html, effective_at, enacted_by, enacted_name)
                    VALUES (?, ?, ?, ?, ?, ?, FROM_UNIXTIME(?), ?, ?)]],
                    values = { lawId, version, bill.kind == 'new' and 'enact' or bill.kind, bill.id, title, bill.vote_html or '', effective, a.citizenid, a.name },
                }
                for _, s in ipairs((chargeStatements(lawId, version, effective, live, charges))) do out[#out + 1] = s end
                out[#out + 1] = {
                    query = "UPDATE blue_mdt_legislation_bills SET status = 'enacted', law_id = ?, law_version = ?, decided_at = NOW() WHERE id = ? AND status = 'passed'",
                    values = { lawId, version, bill.id },
                }
                return out
            end

            local version, ok, failure = 1, nil, nil
            if bill.kind == 'new' then
                ok, failure = mdt.records.create(a, 'law', lawId, statements(1, {}, bill.title), { visibility = 'public', check = stillPassed })
            else
                -- The version number and the live charges are read under the law's lock, so the delta is
                -- computed against the law as it is when this version is written.
                ok, failure = mdt.records.lock('law', lawId, function()
                    local latest = MySQL.single.await('SELECT MAX(version) AS version, UNIX_TIMESTAMP(MAX(effective_at)) AS effectiveAt FROM blue_mdt_legislation_versions WHERE law_id = ?', { lawId })
                    if not latest or not latest.version then return nil, 'not_found' end
                    if latest.effectiveAt and effective < latest.effectiveAt then return nil, 'effective_too_early' end
                    version = latest.version + 1
                    local live = MySQL.query.await('SELECT id, code, title, class, fine, jail_months AS jail, points, description FROM blue_mdt_legislation_charges WHERE law_id = ? AND repealed_at IS NULL', { lawId }) or {}
                    local title = MySQL.scalar.await('SELECT title FROM blue_mdt_legislation_laws WHERE id = ?', { lawId }) or bill.title
                    return mdt.records.update(a, 'law', lawId, statements(version, live, title), { check = stillPassed })
                end)
            end
            if not ok then return nil, failure end

            local summary = ('Version %d (%s), effective %s'):format(version, bill.kind == 'new' and 'enacted' or bill.kind, os.date('%Y-%m-%d %H:%M', effective))
            mdt.revisions.save(a, 'law', lawId, { version = version, kind = bill.kind, bill = bill.id, effectiveAt = effective, charges = #charges }, { summary = summary })
            mdt.revisions.save(a, 'bill', bill.id, nil, { summary = 'Enacted: ' .. summary, changes = { status = { 'passed', 'enacted' } } })
            mdt.audit.log(a, { action = 'bills.enact', record = { type = 'bill', id = bill.id }, details = { law = lawId, version = version, effectiveAt = effective } })
            changed(bill.id)
            mdt.broadcastRecord('law', lawId, 'laws.changed', { id = lawId })
            -- The charges are public even when the law is not: an id-free refresh for every open MDT and portal.
            for _, src in ipairs(GetPlayers()) do mdt.push(tonumber(src), 'penalcode.changed', {}) end
            TriggerEvent('blue_mdt:lawEnacted', { law = lawId, version = version, kind = bill.kind, effectiveAt = effective, bill = bill.id })
            return { law = lawId, version = version, effectiveAt = effective }
        end)
    end

    shared.chargeStatements = chargeStatements
    shared.enact = enact
end
