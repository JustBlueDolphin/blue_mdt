return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local SILENT = shared.SILENT
    local KINDS = shared.KINDS
    local CHOICES = shared.CHOICES
    local OPEN_ENDED = shared.OPEN_ENDED
    local newId = shared.newId
    local cleanSettings = shared.cleanSettings
    local initialSettings = shared.initialSettings
    local cleanCharges = shared.cleanCharges
    local cleanVoters = shared.cleanVoters
    local takenCode = shared.takenCode
    local codesOf = shared.codesOf
    local loadBill = shared.loadBill
    local snapshot = shared.snapshot
    local changed = shared.changed
    local chargeRows = shared.chargeRows
    local tally = shared.tally
    local contains = shared.contains
    local statusIs = shared.statusIs
    local setStatus = shared.setStatus
    local decide = shared.decide
    local openVote = shared.openVote
    local enact = shared.enact
    local isCityHall = shared.isCityHall
    local handOver = shared.handOver
    local sendBack = shared.sendBack

    local settings = initialSettings

    mdt.callback('legislation.bill', { read = true, perm = 'bills.view' }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local target = { type = 'bill', id = id }
        local ok, reason = mdt.can(a, 'bills.view', target)
        if not ok then return nil, reason == 'not_found' and 'not_found' or 'restricted' end

        local bill = loadBill(id)
        if not bill then return nil, 'not_found' end

        local votes = MySQL.query.await('SELECT citizenid, name, choice, UNIX_TIMESTAMP(voted_at) AS at FROM blue_mdt_legislation_votes WHERE bill_id = ? ORDER BY voted_at', { id }) or {}
        local t = { yes = 0, no = 0, abstain = 0 }
        local mine
        for _, v in ipairs(votes) do
            t[v.choice] = (t[v.choice] or 0) + 1
            if v.citizenid == a.citizenid then mine = v.choice end
        end
        local lawTitle, base = nil, nil
        if bill.law_id then
            lawTitle = MySQL.scalar.await('SELECT title FROM blue_mdt_legislation_laws WHERE id = ?', { bill.law_id })
            if bill.status ~= 'enacted' then base = chargeRows(bill.law_id, true) end
        end
        local tags = mdt.tags.of('bill', id)
        local env = mdt.records.envelope('bill', id)
        local toJustice = bill.origin ~= nil or isCityHall(id)

        if not mdt.can(a, 'bills.view', target, { silent = true }) then return nil, 'restricted' end

        local electorate = validate.json(bill.electorate, {})
        local silent = { silent = true }
        local function may(p) return (mdt.can(a, p, target, silent)) end
        local editable = may('bills.edit')
        local status = bill.status
        return {
            id = bill.id, revision = bill.draft_revision, title = bill.title, kind = bill.kind, lawId = bill.law_id, lawTitle = lawTitle, status = status,
            charges = validate.json(bill.charges, {}), baseCharges = base, voters = validate.json(bill.voters, {}),
            quorum = bill.quorum, majority = bill.majority, voteHours = bill.vote_hours,
            openedAt = bill.openedAt, deadline = bill.deadline, decidedAt = bill.decidedAt, result = validate.json(bill.result, nil),
            lawVersion = bill.law_version, author = bill.created_name, createdAt = bill.createdAt, updatedAt = bill.updatedAt,
            frozen = bill.vote_html ~= nil, frozenHtml = bill.vote_html, votes = votes, tally = t, myVote = mine,
            voterCount = #electorate, eligible = contains(electorate, a.citizenid), tags = tags,
            department = env and env.department, review = settings.review or toJustice, toJustice = toJustice, returnReason = bill.return_reason,
            can = {
                edit = status == 'draft' and editable,
                -- The right records.setTags also asks for: tags decide who may read.
                tags = status == 'draft' and editable and may('bills.access'),
                submit = status == 'draft' and editable,
                withdraw = (status == 'draft' or status == 'review') and editable,
                review = status == 'review' and may('bills.review'),
                vote = status == 'vote' and mine == nil and contains(electorate, a.citizenid) and may('bills.vote'),
                close = status == 'vote' and may('bills.review'),
                enact = status == 'passed' and may('bills.enact') and mdt.access.heldBy(a, 'bills.enact', shared.COURT),
                delete = (status == 'draft' or status == 'withdrawn' or status == 'rejected') and may('bills.delete'),
            },
        }
    end)


    mdt.callback('legislation.createBill', { perm = 'bills.create' }, function(a, data)
        local title = validate.text(data.title, 160)
        local kind = validate.enum(data.kind or 'new', KINDS)
        if not title or not kind then return nil, 'bad_request' end

        local lawId, charges = nil, {}
        if kind ~= 'new' then
            lawId = validate.id(data.lawId)
            if not lawId or not mdt.can(a, 'laws.view', { type = 'law', id = lawId }) then return nil, 'not_found' end
            if kind == 'amend' then
                for _, row in ipairs(chargeRows(lawId, true)) do
                    charges[#charges + 1] = { code = row.code, title = row.title, class = row.class, fine = row.fine, jail = row.jail, points = row.points, description = row.description }
                end
            end
        end

        local voters = settings.voterRole and { mode = 'role', role = settings.voterRole } or { mode = 'people', people = {} }
        local ok, err, id
        for _ = 1, 3 do
            id = newId('BILL')
            ok, err = mdt.records.create(a, 'bill', id, {
                { query = [[INSERT INTO blue_mdt_legislation_bills (id, title, kind, law_id, charges, voters, quorum, majority, vote_hours, created_by, created_name)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)]], values = { id, title, kind, lawId, json.encode(charges), json.encode(voters), settings.quorum, settings.majority, settings.voteHours, a.citizenid, a.name } },
            })
            if err ~= 'already_exists' then break end
        end
        if not ok then return nil, err end

        mdt.revisions.save(a, 'bill', id, { title = title, status = 'draft', charges = charges, voters = voters, quorum = settings.quorum, majority = settings.majority, voteHours = settings.voteHours }, { summary = 'Drafted' })
        mdt.audit.log(a, { action = 'bills.create', record = { type = 'bill', id = id }, details = { kind = kind, law = lawId } })
        changed(id)
        return { id = id }
    end)


    mdt.callback('legislation.saveBill', { perm = 'bills.edit', maxBytes = 96 * 1024 }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local target = { type = 'bill', id = id }
        if not mdt.can(a, 'bills.edit', target) or not mdt.can(a, 'bills.view', target, SILENT) then return nil, 'no_permission' end
        local bill = loadBill(id)
        if not bill then return nil, 'not_found' end
        if bill.status ~= 'draft' then return nil, 'not_draft' end
        local revision = validate.int(data.revision, 1)
        if not revision or bill.draft_revision ~= revision then return nil, 'revision_conflict' end

        local before = snapshot(bill)
        local title = data.title == nil and bill.title or validate.text(data.title, 160)
        local charges, err = before.charges, nil
        if data.charges ~= nil and bill.kind ~= 'repeal' then charges, err = cleanCharges(data.charges) end
        if not title or not charges then return nil, err or 'bad_request' end
        local voters = data.voters == nil and before.voters or cleanVoters(data.voters)
        if not voters then return nil, 'too_many_voters' end
        local quorum = data.quorum == nil and bill.quorum or validate.int(data.quorum, 0, 100)
        local majority = data.majority == nil and bill.majority or validate.int(data.majority, 50, 99)
        local hours = data.voteHours == nil and bill.vote_hours or validate.int(data.voteHours, 1, 720)
        if not (quorum and majority and hours) then return nil, 'bad_request' end

        -- A draft may reuse a code whose repeal is already scheduled (its effective date is not known yet);
        -- enactment checks the actual dates.
        local taken = takenCode(codesOf(charges), bill.law_id, OPEN_ENDED)
        if taken then return nil, 'code_taken' end

        local after = { title = title, status = bill.status, charges = charges, voters = voters, quorum = quorum, majority = majority, voteHours = hours }
        local changes = mdt.audit.diff(before, after)
        local check = statusIs(id, 'draft', 'not_draft', revision)
        if not changes then
            local ok, reason = mdt.records.lock('bill', id, check)
            if not ok then return nil, reason end
            if not mdt.can(a, 'bills.view', target, SILENT) then return nil, 'restricted' end
            return { id = id, revision = revision, draft = before }
        end

        local ok, failure = mdt.records.update(a, 'bill', id, {
            { query = [[UPDATE blue_mdt_legislation_bills SET title = ?, charges = ?, voters = ?, quorum = ?, majority = ?, vote_hours = ?,
                draft_revision = draft_revision + 1 WHERE id = ? AND status = 'draft' AND draft_revision = ?]],
                values = { title, json.encode(charges), json.encode(voters), quorum, majority, hours, id, revision } },
        }, { check = check })
        if not ok then return nil, failure end
        mdt.revisions.save(a, 'bill', id, after, { summary = 'Edited' })
        mdt.audit.log(a, { action = 'bills.edit', record = { type = 'bill', id = id }, details = changes })
        changed(id)
        if not mdt.can(a, 'bills.view', target, SILENT) then return nil, 'restricted' end
        return { id = id, revision = revision + 1, draft = after }
    end)


    local ACTIONS <const> = { submit = true, approve = true, ['return'] = true, reject = true, withdraw = true, close = true, enact = true }
    local REVIEW <const> = { approve = true, ['return'] = true, reject = true, close = true }

    mdt.callback('legislation.advance', { custom = true, reason = 'Each step is a checked update of the bill naming its own action permission (bills.edit, bills.review, bills.enact), re-checked at commit under the bill lock.' }, function(a, data)
        local id = validate.id(data.id)
        local action = validate.enum(data.action, ACTIONS)
        if not id or not action then return nil, 'bad_request' end
        local target = { type = 'bill', id = id }
        if not mdt.can(a, 'bills.view', target) then return nil, 'restricted' end
        if action == 'enact' then return enact(a, id, data) end

        -- One scoped check for a clear answer up front; the checked update re-checks the same permission on the
        -- bill at commit, under its lock, after every await.
        local step = REVIEW[action] and 'review' or nil
        if not mdt.can(a, step and 'bills.review' or 'bills.edit', target) then return nil, 'no_permission' end
        local bill = loadBill(id)
        if not bill then return nil, 'not_found' end
        local s = bill.status
        local revision = validate.int(data.revision, 1)
        if (s == 'draft' or s == 'review') and revision ~= bill.draft_revision then return nil, 'revision_conflict' end

        local ok, err
        if action == 'submit' and s == 'draft' then
            if isCityHall(id) then ok, err = handOver(a, id, settings, revision)
            elseif settings.review then ok, err = setStatus(a, id, 'draft', 'review', nil, 'Sent to review', nil, revision)
            else ok, err = openVote(a, id, 'draft', nil, revision) end
        elseif action == 'approve' and s == 'review' then ok, err = openVote(a, id, 'review', step, revision)
        elseif action == 'return' and s == 'review' and bill.origin then ok, err = sendBack(a, id, data.reason, revision)
        elseif action == 'return' and s == 'review' then ok, err = setStatus(a, id, 'review', 'draft', nil, 'Returned to draft', step, revision)
        elseif action == 'reject' and s == 'review' then ok, err = setStatus(a, id, 'review', 'rejected', { { 'decided_at', nil, 'NOW()' } }, 'Rejected in review', step, revision)
        elseif action == 'withdraw' and (s == 'draft' or s == 'review') then ok, err = setStatus(a, id, s, 'withdrawn', nil, 'Withdrawn', nil, revision)
        elseif action == 'close' and s == 'vote' then ok, err = decide(a, id)
        else return nil, 'bad_status' end

        if not ok then return nil, err end
        return { id = id }
    end)

    -- Casting a ballot writes the votes table, not the bill: one row per voter (primary key), accepted only while
    -- the vote is open and only from the electorate fixed when it opened. Ballots and closing are serialised on
    -- the bill's lock, so a ballot is either counted in the result or refused.
    mdt.callback('legislation.vote', { perm = 'bills.vote' }, function(a, data)
        local id = validate.id(data.id)
        local choice = validate.enum(data.choice, CHOICES)
        if not id or not choice then return nil, 'bad_request' end
        local target = { type = 'bill', id = id }
        if not mdt.can(a, 'bills.view', target) then return nil, 'restricted' end

        return mdt.records.lock('bill', id, function()
            local bill = loadBill(id)
            if not bill then return nil, 'not_found' end
            if bill.status ~= 'vote' or (bill.deadline and bill.deadline <= os.time()) then return nil, 'not_voting' end
            local electorate = validate.json(bill.electorate, {})
            if not contains(electorate, a.citizenid) then return nil, 'not_eligible' end
            -- The reads above awaited: the voter must still see the bill.
            if not mdt.can(a, 'bills.view', target, SILENT) then return nil, 'restricted' end

            -- A checked action write on the bill: bills.vote is checked against the bill itself at commit, so a reader
            -- from another department (sharing, a named grant) never votes. Ballots hold this lock, so the check holds.
            local ok, err = mdt.records.update(a, 'bill', id, { { query = [[INSERT IGNORE INTO blue_mdt_legislation_votes (bill_id, citizenid, name, choice)
            SELECT ?, ?, ?, ? FROM blue_mdt_legislation_bills WHERE id = ? AND status = 'vote' AND vote_deadline > NOW()]], values = { id, a.citizenid, a.name, choice, id } } }, {
                action = 'vote',
                check = function()
                    for _, row in ipairs(MySQL.query.await('SELECT citizenid FROM blue_mdt_legislation_votes WHERE bill_id = ? AND citizenid = ?', { id, a.citizenid }) or {}) do
                        if row.citizenid == a.citizenid then return false, 'already_voted' end
                    end
                    local live = loadBill(id)
                    if not live or live.status ~= 'vote' or (live.deadline and live.deadline <= os.time()) then return false, 'not_voting' end
                    return true
                end,
            })
            if not ok then return nil, err end

            mdt.audit.log(a, { action = 'bills.vote', record = target, details = { choice = choice } })
            mdt.revisions.save(a, 'bill', id, nil, { summary = ('Voted %s'):format(choice), changes = { vote = { nil, choice } } })

            local t = tally(id)
            if t.yes + t.no + t.abstain >= #electorate then decide(nil, id) else changed(id) end
            return { id = id, choice = choice }
        end)
    end)

    mdt.callback('legislation.deleteBill', { perm = 'bills.delete' }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local bill = loadBill(id)
        if not bill then return nil, 'not_found' end
        if bill.status ~= 'draft' and bill.status ~= 'withdrawn' and bill.status ~= 'rejected' then return nil, 'bad_status' end
        local readers = mdt.readers('bill', id)
        local ok, err = mdt.records.delete(a, 'bill', id, {
            { query = "DELETE FROM blue_mdt_legislation_bills WHERE id = ? AND status IN ('draft', 'withdrawn', 'rejected')", values = { id } },
            { query = 'DELETE FROM blue_mdt_legislation_votes WHERE bill_id = ?', values = { id } },
        })
        if not ok then return nil, err end
        mdt.audit.log(a, { action = 'bills.delete', record = { type = 'bill', id = id }, details = { title = bill.title, status = bill.status } })
        mdt.pushActors(readers, 'legislation.changed', { id = id })
        return true
    end)

    mdt.callback('legislation.settings', { read = true, perm = 'bills.view' }, function()
        return settings
    end)

    mdt.callback('legislation.saveSettings', { perm = 'legislation.manage' }, function(a, data)
        if not mdt.access.heldBy(a, 'legislation.manage', shared.COURT) then return nil, 'no_permission' end
        local input = data.settings
        if type(input) ~= 'table' then return nil, 'bad_request' end
        -- Out-of-range values are refused here rather than quietly replaced by the defaults.
        for key, range in pairs({ quorum = { 0, 100 }, majority = { 50, 99 }, voteHours = { 1, 720 } }) do
            if input[key] ~= nil and not validate.int(input[key], range[1], range[2]) then return nil, 'bad_settings' end
        end
        local updated = cleanSettings(input)
        if input.voterRole ~= nil and not updated.voterRole then return nil, 'stale' end
        local changes = mdt.audit.diff(settings, updated)
        -- audit.diff walks the new keys. Clearing just the default role also
        -- needs to persist, including when every numeric setting is unchanged.
        if settings.voterRole and not updated.voterRole then
            changes = changes or {}
            changes.voterRole = { settings.voterRole }
        end
        if not changes then return settings end
        MySQL.query.await('INSERT INTO blue_mdt_legislation_settings (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)', { 'process', json.encode(updated) })
        settings = updated
        mdt.audit.log(a, { action = 'legislation.manage', details = changes })
        return settings
    end)
end
