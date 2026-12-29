return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local announce = shared.announce
    local ROLES = shared.ROLES
    local VISIBILITY = shared.VISIBILITY
    local HEARING_KINDS = shared.HEARING_KINDS
    local HEARING_STATUS = shared.HEARING_STATUS
    local ATTENDANCE = shared.ATTENDANCE
    local MAX_PARTIES = shared.MAX_PARTIES
    local newId = shared.newId
    local contains = shared.contains
    local SILENT = shared.SILENT
    local cleanCase = shared.cleanCase
    local cleanParties = shared.cleanParties
    local readers = shared.readers
    local partyStatements = shared.partyStatements
    local partiesOf = shared.partiesOf
    local partyKeys = shared.partyKeys
    local mayAcl = shared.mayAcl
    local grantStatements = shared.grantStatements
    local withParties = shared.withParties
    local utc = shared.utc
    local hearingChanged = shared.hearingChanged

    -- Hearings.
    local HEARING_FIELDS <const> = [[id, kind, title, case_no, doc_id, UNIX_TIMESTAMP(starts_at) AS startsAt, duration, courtroom, judge, judge_name, status,
    created_by, UNIX_TIMESTAMP(created_at) AS createdAt, UNIX_TIMESTAMP(updated_at) AS updatedAt]]

    local function loadHearing(id)
        return MySQL.single.await('SELECT ' .. HEARING_FIELDS .. ' FROM blue_mdt_courts_hearings WHERE id = ?', { id })
    end

    ---Hearing fields from a payload, over `current` when editing. The judge is also kept as a party.
    local function cleanHearing(a, data, current, previousParties)
        current = current or {}
        local now = os.time()
        local h = {
            title = data.title == nil and current.title or validate.text(data.title, 160),
            kind = data.kind == nil and (current.kind or 'other') or validate.enum(data.kind, HEARING_KINDS),
            startsAt = data.startsAt == nil and current.startsAt or validate.int(data.startsAt, now - 7 * 86400, now + 366 * 86400),
            duration = data.duration == nil and (current.duration or 60) or validate.int(data.duration, 5, 720),
            courtroom = data.courtroom == nil and (current.courtroom or '') or validate.text(data.courtroom, 48, true),
            status = data.status == nil and (current.status or 'scheduled') or validate.enum(data.status, HEARING_STATUS),
            judge = current.judge, judgeName = current.judge_name, docId = current.doc_id, caseNo = current.case_no,
        }
        if not (h.title and h.kind and h.startsAt and h.duration and h.courtroom and h.status) then return nil, 'bad_request' end

        if data.caseNo ~= nil then
            local caseNo, err = cleanCase(data.caseNo)
            if err then return nil, err end
            h.caseNo = caseNo
        end
        if data.docId ~= nil then
            if data.docId == '' then h.docId = nil else
                local docId = validate.id(data.docId)
                if not docId or (docId ~= current.doc_id and not mdt.can(a, 'court.view', { type = 'court_doc', id = docId }, SILENT)) then return nil, 'bad_doc' end
                h.docId = docId
                if not h.caseNo then h.caseNo = MySQL.scalar.await('SELECT case_no FROM blue_mdt_courts_docs WHERE id = ?', { docId }) end
            end
        end
        if data.judge ~= nil then
            if data.judge == '' then h.judge, h.judgeName = nil, nil else
                local cid = validate.citizenid(data.judge)
                local info = cid and mdt.records.info('person', { cid })[cid]
                if not info then return nil, 'bad_judge' end
                h.judge, h.judgeName = cid, info.title
            end
        end

        local list = data.parties
        if list == nil then
            h.parties = {}
            for i, p in ipairs(previousParties or {}) do h.parties[i] = { citizenid = p.citizenid, role = p.role, name = p.name, attendance = p.attendance } end
        else
            if type(list) ~= 'table' then return nil, 'bad_request' end
            local parties, err = cleanParties(list, previousParties)
            if not parties then return nil, err end
            h.parties = parties
        end
        -- A new judge replaces the old one on the party list, and so as a named reader.
        if data.judge ~= nil and current.judge and current.judge ~= h.judge then
            for i = #h.parties, 1, -1 do
                if h.parties[i].citizenid == current.judge and h.parties[i].role == 'judge' then table.remove(h.parties, i) end
            end
        end
        if h.judge then
            local present = false
            for _, p in ipairs(h.parties) do if p.citizenid == h.judge and p.role == 'judge' then present = true end end
            if not present then
                if #h.parties >= MAX_PARTIES then return nil, 'too_large' end
                local kept
                for _, p in ipairs(previousParties or {}) do if p.citizenid == h.judge and p.role == 'judge' then kept = p.attendance end end
                h.parties[#h.parties + 1] = { citizenid = h.judge, role = 'judge', name = h.judgeName, attendance = kept }
            end
        end
        return h
    end

    local function hearingSnapshot(h)
        return { title = h.title, kind = h.kind, startsAt = h.startsAt, duration = h.duration, courtroom = h.courtroom, status = h.status, judge = h.judge, docId = h.docId, caseNo = h.caseNo, parties = partyKeys(h.parties) }
    end

    local function partyIds(parties)
        local out = {}
        for _, p in ipairs(parties) do if not contains(out, p.citizenid) then out[#out + 1] = p.citizenid end end
        return out
    end

    -- Notifications about hearings never carry the title (it may be restricted); only the time and courtroom.
    local function hearingNotice(prefix, h)
        return ('%s %s%s'):format(prefix, utc(h.startsAt), (h.courtroom and h.courtroom ~= '') and (', ' .. h.courtroom) or '')
    end

    -- One row per character, even with several roles. A former party only
    -- learns that their original appointment is off, never where it moved.
    local function queueNotices(statements, id, h, current, previous, moved)
        local recipients, old, active = {}, partyIds(previous or {}), partyIds(h.parties)
        local scheduled = h.status == 'scheduled'
        local wasScheduled = current and current.status == 'scheduled'
        local cancelled = current and h.status == 'cancelled' and current.status ~= 'cancelled'
        if scheduled then
            for _, cid in ipairs(active) do
                local added = not wasScheduled or not contains(old, cid)
                if added or moved then
                    local prefix = added and 'Court hearing scheduled:' or 'Court hearing moved to'
                    recipients[cid] = { kind = 'hearing', title = hearingNotice(prefix, h), link = { page = 'hearing', params = { id = id } } }
                end
            end
        end
        for _, cid in ipairs(old) do
            local removed = not contains(active, cid)
            if cancelled or (wasScheduled and removed) then
                local prefix = cancelled and 'Court hearing cancelled:' or 'Your court appearance cancelled:'
                recipients[cid] = { kind = 'hearing', title = hearingNotice(prefix, current),
                    link = not removed and { page = 'hearing', params = { id = id } } or nil }
            end
        end
        return mdt.notify.enqueue(statements, recipients)
    end

    mdt.callback('courts.hearings', { read = true, perm = 'hearings.view' }, function(a, data)
        local from, to = validate.int(data.from, 0), validate.int(data.to, 0)
        local ranged = from and to and to > from and to - from <= 42 * 86400
        local page = validate.page(data, 25)
        local query = validate.text(data.query, 64, true) or ''
        local like = validate.like(query)
        local missed = data.status == 'missed' and 1 or 0
        local status = missed == 0 and validate.enum(data.status, HEARING_STATUS) or ''
        local mine = validate.bool(data.mine) and 1 or 0
        local where, policy = mdt.sqlFilter(a, 'hearings.view', 'hearing', 'r')
        local base = [[ FROM blue_mdt_courts_hearings h JOIN blue_mdt_records r ON r.record_type = 'hearing' AND r.record_id = h.id
        WHERE (? = 0 OR (h.starts_at >= FROM_UNIXTIME(?) AND h.starts_at < FROM_UNIXTIME(?)))
        AND (? = '' OR h.title LIKE ? OR h.case_no LIKE ? OR h.courtroom LIKE ?) AND (? = '' OR h.status = ?)
        AND (? = 0 OR h.status = 'missed' OR EXISTS (SELECT 1 FROM blue_mdt_courts_parties p WHERE p.record_type = 'hearing' AND p.record_id = h.id AND p.attendance = 'missed'))
        AND (? = 0 OR EXISTS (SELECT 1 FROM blue_mdt_courts_parties p WHERE p.record_type = 'hearing' AND p.record_id = h.id AND p.citizenid = ?)) AND ]] .. where
        local params = { ranged and 1 or 0, from or 0, to or 0, query, like, like, like, status, status, missed, mine, a.citizenid }
        for _, v in ipairs(policy) do params[#params + 1] = v end
        local select = [[SELECT h.id, h.kind, h.title, h.case_no AS caseNo, h.doc_id AS docId, UNIX_TIMESTAMP(h.starts_at) AS startsAt, h.duration, h.courtroom,
        h.judge_name AS judge, h.status, r.visibility]]

        if ranged then
            -- A calendar range is bounded (at most six weeks), so it comes back whole.
            local rows = MySQL.query.await(select .. base .. ' ORDER BY h.starts_at LIMIT 300', params) or {}
            rows = mdt.filter(a, 'hearings.view', 'hearing', rows)
            return { rows = rows, total = #rows, page = 1, perPage = #rows }
        end
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        params[#params + 1], params[#params + 2] = page.perPage, page.offset
        local rows = MySQL.query.await(select .. base .. ' ORDER BY h.starts_at DESC LIMIT ? OFFSET ?', params) or {}
        return validate.pageResult(mdt.filter(a, 'hearings.view', 'hearing', rows), total, page)
    end)

    mdt.callback('courts.hearing', { read = true, perm = 'hearings.view' }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local target = { type = 'hearing', id = id }
        local ok, reason = mdt.can(a, 'hearings.view', target)
        if not ok then return nil, reason == 'not_found' and 'not_found' or 'restricted' end
        local h = loadHearing(id)
        if not h then return nil, 'not_found' end
        local parties = partiesOf('hearing', id)
        local tags = mdt.tags.of('hearing', id)
        local env = mdt.records.envelope('hearing', id)
        if not mdt.can(a, 'hearings.view', target, SILENT) then return nil, 'restricted' end
        local function may(p) return (mdt.can(a, p, target, SILENT)) end
        return {
            id = h.id, kind = h.kind, title = h.title, caseNo = h.case_no, docId = h.doc_id, startsAt = h.startsAt, duration = h.duration,
            courtroom = h.courtroom, judge = h.judge, judgeName = h.judge_name, status = h.status, createdAt = h.createdAt, updatedAt = h.updatedAt,
            parties = parties, tags = tags, visibility = env and env.visibility or 'internal',
            overdue = h.status == 'scheduled' and h.startsAt + h.duration * 60 < os.time(),
            can = { edit = may('hearings.edit'), delete = may('hearings.delete') },
        }
    end)

    mdt.callback('courts.scheduleHearing', { perm = 'hearings.create', maxBytes = 16 * 1024 }, function(a, data)
        if not mdt.access.heldBy(a, 'hearings.create', shared.COURT) then return nil, 'no_permission' end
        local visibility = validate.enum(data.visibility or 'internal', VISIBILITY)
        if not visibility or validate.text(data.title, 160) == nil or data.startsAt == nil then return nil, 'bad_request' end
        local h, err = cleanHearing(a, data, nil, nil)
        if not h then return nil, err end

        local people = readers(h.parties)
        local wantsAcl = #people > 0
        local withAcl = wantsAcl and mayAcl(a, 'hearings.access')
        local ok, id, deliver
        for _ = 1, 3 do
            id = newId('HRG')
            local statements = {
                { query = [[INSERT INTO blue_mdt_courts_hearings (id, kind, title, case_no, doc_id, starts_at, duration, courtroom, judge, judge_name, status, created_by)
                VALUES (?, ?, ?, ?, ?, FROM_UNIXTIME(?), ?, ?, ?, ?, ?, ?)]], values = { id, h.kind, h.title, h.caseNo, h.docId, h.startsAt, h.duration, h.courtroom, h.judge, h.judgeName, h.status, a.citizenid } },
            }
            for _, s in ipairs(partyStatements('hearing', id, h.parties)) do statements[#statements + 1] = s end
            if withAcl then for _, s in ipairs(grantStatements('hearing', id, people)) do statements[#statements + 1] = s end end
            deliver = queueNotices(statements, id, h)
            ok, err = mdt.records.create(a, 'hearing', id, statements, { visibility = visibility, acl = withAcl and { people = people } or nil })
            if err ~= 'already_exists' then break end
        end
        if not ok then return nil, err end

        deliver()
        mdt.revisions.save(a, 'hearing', id, hearingSnapshot(h), { summary = 'Scheduled' })
        mdt.audit.log(a, { action = 'hearings.create', record = { type = 'hearing', id = id }, details = { startsAt = h.startsAt, visibility = visibility } })
        local defendants = {}
        for _, p in ipairs(h.parties) do if p.role == 'defendant' then defendants[#defendants + 1] = p.citizenid end end
        announce.emit('hearing.scheduled', { type = 'hearing', id = id }, { startsAt = h.startsAt, courtroom = h.courtroom, status = h.status, defendants = defendants })
        hearingChanged(id)
        return { id = id, aclSkipped = wantsAcl and not withAcl }
    end)

    mdt.callback('courts.updateHearing', { perm = 'hearings.edit', maxBytes = 16 * 1024 }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local target = { type = 'hearing', id = id }
        if not mdt.can(a, 'hearings.edit', target) then return nil, 'no_permission' end

        -- Read and written under the hearing's lock, with the readers' ACL following the parties.
        local result
        local ok, err = mdt.records.lock('hearing', id, function()
            local current = loadHearing(id)
            if not current then return nil, 'not_found' end
            local previousParties = partiesOf('hearing', id)
            local h, herr = cleanHearing(a, data, current, previousParties)
            if not h then return nil, herr end

            local before = hearingSnapshot({ title = current.title, kind = current.kind, startsAt = current.startsAt, duration = current.duration, courtroom = current.courtroom,
                status = current.status, judge = current.judge, docId = current.doc_id, caseNo = current.case_no, parties = previousParties })
            local after = hearingSnapshot(h)
            local changes = mdt.audit.diff(before, after)
            if not changes then result = {}; return true end

            local moved = changes.startsAt ~= nil or changes.courtroom ~= nil
            local restored = changes.status ~= nil and h.status == 'scheduled'
            local statements = {
                { query = [[UPDATE blue_mdt_courts_hearings SET kind = ?, title = ?, case_no = ?, doc_id = ?, starts_at = FROM_UNIXTIME(?), duration = ?, courtroom = ?,
                judge = ?, judge_name = ?, status = ?, reminded_at = IF(?, NULL, reminded_at) WHERE id = ?]],
                    values = { h.kind, h.title, h.caseNo, h.docId, h.startsAt, h.duration, h.courtroom, h.judge, h.judgeName, h.status, moved or restored, id } },
            }
            local partiesChanged = changes.parties or changes.judge
            if partiesChanged then
                for _, s in ipairs(partyStatements('hearing', id, h.parties)) do statements[#statements + 1] = s end
            end
            local deliver = queueNotices(statements, id, h, current, previousParties, moved)
            local function write() return mdt.records.update(a, 'hearing', id, statements) end
            local done, skipped
            if partiesChanged then done, skipped = withParties(a, 'hearing', id, 'hearings.access', previousParties, h.parties, statements, write)
            else done, skipped = write() end
            if not done then return nil, skipped end
            deliver()
            result = { h = h, after = after, changes = changes, moved = moved, aclSkipped = skipped == true }
            return true
        end)
        if not ok then return nil, err end
        if not result.changes then return { id = id } end

        local h, changes = result.h, result.changes
        mdt.revisions.save(a, 'hearing', id, result.after, { summary = changes.status and ('Status: %s'):format(h.status) or result.moved and 'Rescheduled' or 'Edited' })
        mdt.audit.log(a, { action = 'hearings.edit', record = target, details = changes })
        hearingChanged(id)
        return { id = id, aclSkipped = result.aclSkipped }
    end)

    mdt.callback('courts.attendance', { perm = 'hearings.edit' }, function(a, data)
        local id = validate.id(data.id)
        local cid = validate.citizenid(data.citizenid)
        local role = validate.enum(data.role, ROLES)
        local value = validate.enum(data.value, ATTENDANCE)
        if not id or not cid or not role or not value then return nil, 'bad_request' end
        local target = { type = 'hearing', id = id }
        if not mdt.can(a, 'hearings.edit', target) then return nil, 'no_permission' end
        local stored = value ~= 'none' and value or nil
        local previous
        -- The party is re-read under the hearing's lock, right before the write.
        local ok, err = mdt.records.update(a, 'hearing', id, {
            { query = "UPDATE blue_mdt_courts_parties SET attendance = ? WHERE record_type = 'hearing' AND record_id = ? AND citizenid = ? AND role = ?", values = { stored, id, cid, role } },
        }, { check = function()
            local row = MySQL.single.await("SELECT attendance FROM blue_mdt_courts_parties WHERE record_type = 'hearing' AND record_id = ? AND citizenid = ? AND role = ?", { id, cid, role })
            if not row then return false, 'not_found' end
            if row.attendance == stored then return false, 'unchanged' end
            previous = row.attendance
            return true
        end })
        if not ok then
            if err == 'unchanged' then return true end
            return nil, err
        end
        local changes = { [('attendance.%s.%s'):format(cid, role)] = { previous, stored } }
        mdt.revisions.save(a, 'hearing', id, nil, { summary = ('Attendance: %s'):format(value), changes = changes })
        mdt.audit.log(a, { action = 'hearings.attendance', record = target, details = changes })
        hearingChanged(id)
        return true
    end)

    mdt.callback('courts.deleteHearing', { perm = 'hearings.delete' }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local readers = mdt.readers('hearing', id)
        local ok, err = mdt.records.delete(a, 'hearing', id, {
            { query = 'DELETE FROM blue_mdt_courts_hearings WHERE id = ?', values = { id } },
            { query = "DELETE FROM blue_mdt_courts_parties WHERE record_type = 'hearing' AND record_id = ?", values = { id } },
            { query = "DELETE FROM blue_mdt_courts_party_acl WHERE record_type = 'hearing' AND record_id = ?", values = { id } },
        })
        if not ok then return nil, err end
        mdt.audit.log(a, { action = 'hearings.delete', record = { type = 'hearing', id = id } })
        mdt.pushActors(readers, 'hearings.changed', { id = id })
        return true
    end)

    shared.loadHearing = loadHearing
    shared.partyIds = partyIds
    shared.hearingNotice = hearingNotice
end
