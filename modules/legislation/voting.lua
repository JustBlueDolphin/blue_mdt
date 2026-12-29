return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local system = shared.system
    local STATUSES = shared.STATUSES
    local MAX_VOTERS = shared.MAX_VOTERS
    local cleanVoters = shared.cleanVoters
    local loadBill = shared.loadBill
    local changed = shared.changed

    -- Bills (MDT only).
    mdt.callback('legislation.bills', { read = true, perm = 'bills.view' }, function(a, data)
        local page = validate.page(data, 25)
        local query = validate.text(data.query, 64, true) or ''
        local status = validate.enum(data.status, STATUSES) or ''
        local like = validate.like(query)
        local where, policy = mdt.sqlFilter(a, 'bills.view', 'bill', 'r')
        local statusSql = status == 'open' and "b.status IN ('draft', 'review', 'vote', 'passed')" or "(? = '' OR b.status = ?)"
        local base = [[ FROM blue_mdt_legislation_bills b JOIN blue_mdt_records r ON r.record_type = 'bill' AND r.record_id = b.id
        WHERE (? = '' OR b.title LIKE ? OR b.id LIKE ?) AND ]] .. statusSql .. ' AND ' .. where
        local params = { query, like, like }
        if status ~= 'open' then params[#params + 1], params[#params + 2] = status, status end
        for _, v in ipairs(policy) do params[#params + 1] = v end
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        params[#params + 1], params[#params + 2] = page.perPage, page.offset
        local rows = MySQL.query.await([[SELECT b.id, b.title, b.kind, b.status, b.law_id AS lawId, b.created_name AS author,
        UNIX_TIMESTAMP(b.vote_deadline) AS deadline, UNIX_TIMESTAMP(b.updated_at) AS updatedAt]] .. base .. ' ORDER BY b.updated_at DESC LIMIT ? OFFSET ?', params) or {}
        return validate.pageResult(mdt.filter(a, 'bills.view', 'bill', rows), total, page)
    end)

    local function tally(id)
        local t = { yes = 0, no = 0, abstain = 0 }
        for _, row in ipairs(MySQL.query.await('SELECT choice, COUNT(*) AS n FROM blue_mdt_legislation_votes WHERE bill_id = ? GROUP BY choice', { id }) or {}) do
            if t[row.choice] then t[row.choice] = row.n end
        end
        return t
    end

    local function quorumNeeded(count, percent)
        return math.max(1, math.ceil(count * percent / 100))
    end

    ---Pass or fail: quorum is the share of voters who must vote; majority is the share of yes among yes and no
    ---votes that must be exceeded. Abstentions count for quorum only.
    ---@param t { yes: integer, no: integer, abstain: integer }
    ---@param voters integer
    ---@param quorum integer percent
    ---@param majority integer percent
    local function outcome(t, voters, quorum, majority)
        local cast = t.yes + t.no + t.abstain
        local needed = quorumNeeded(voters, quorum)
        local quorate = cast >= needed
        return {
            yes = t.yes, no = t.no, abstain = t.abstain, cast = cast, voters = voters, needed = needed,
            quorate = quorate, passed = quorate and t.yes * 100 > majority * (t.yes + t.no),
        }
    end

    local function contains(list, value)
        for _, v in ipairs(list or {}) do if v == value then return true end end
        return false
    end

    ---The bill's status update. extras: { { column, value, expression? } }; column names are constants from this file.
    local function statusUpdate(id, from, to, extras)
        -- A return and resubmission must invalidate earlier reviews even when
        -- the structured fields did not change (the document may have).
        local sets, values = { 'status = ?', 'draft_revision = draft_revision + 1' }, { to }
        for _, e in ipairs(extras or {}) do
            sets[#sets + 1] = ('%s = %s'):format(e[1], e[3] or '?')
            if e[2] ~= nil or not e[3] then values[#values + 1] = e[2] end
        end
        values[#values + 1], values[#values + 2] = id, from
        return { query = 'UPDATE blue_mdt_legislation_bills SET ' .. table.concat(sets, ', ') .. ' WHERE id = ? AND status = ?', values = values }
    end

    ---A `check` for the checked update: the bill is still in `from`, read under its lock right before the write.
    local function statusIs(id, from, code, revision)
        return function()
            local row = MySQL.single.await('SELECT status, draft_revision FROM blue_mdt_legislation_bills WHERE id = ?', { id })
            if not row or row.status ~= from then return false, code or 'bad_status' end
            if revision and row.draft_revision ~= revision then return false, 'revision_conflict' end
            return true
        end
    end

    local function recordStep(a, id, from, to, summary)
        mdt.revisions.save(a, 'bill', id, nil, { summary = summary, changes = { status = { from, to } } })
        mdt.audit.log(a, { action = 'bills.' .. to, record = { type = 'bill', id = id }, details = { from = from, to = to } })
        changed(id)
    end

    ---Moves a bill between statuses, holding the bill and its document rooms (the text turns read only or
    ---editable in the same step). `action` is the permission checked on the bill at commit: nil for bills.edit,
    ---'review' for bills.review. Both act only on the owning department's bills.
    local function setStatus(a, id, from, to, extras, summary, action, revision)
        local ok, err = mdt.docs.lock('bill', id, function()
            return mdt.records.update(a, 'bill', id, { statusUpdate(id, from, to, extras) }, { action = action, check = statusIs(id, from, nil, revision) })
        end)
        if not ok then return nil, err end
        recordStep(a, id, from, to, summary)
        return true
    end

    local function notifyBill(cid, bill, title)
        if cid then mdt.notify.send(cid, { kind = 'approval', title = title, protected = { doc = 'legislation.bill', id = bill.id } }) end
    end


    ---Closes a vote under the bill's lock. Ballots are cast under the same lock, so the tally counts every
    ---accepted ballot and none lands after it. `a` nil: the system closes it, and only once the deadline passed
    ---or every voter voted (both re-checked here).
    local function decide(a, id)
        local bill, result
        local ok, err = mdt.records.lock('bill', id, function()
            bill = loadBill(id)
            if not bill or bill.status ~= 'vote' then return nil, 'not_voting' end
            local electorate = validate.json(bill.electorate, {})
            local t = tally(id)
            local over = bill.deadline ~= nil and bill.deadline <= os.time()
            if not a and not over and t.yes + t.no + t.abstain < #electorate then return nil, 'still_open' end
            result = outcome(t, #electorate, bill.quorum, bill.majority)
            local statement = { query = "UPDATE blue_mdt_legislation_bills SET status = ?, result = ?, decided_at = NOW() WHERE id = ? AND status = 'vote'",
                values = { result.passed and 'passed' or 'rejected', json.encode(result), id } }
            if a then return mdt.records.update(a, 'bill', id, { statement }, { action = 'review', check = statusIs(id, 'vote', 'not_voting') }) end
            return system.update('bill', id, { statement }, { reason = over and 'Vote deadline passed' or 'Every voter voted', check = statusIs(id, 'vote', 'not_voting') })
        end)
        if not ok then return nil, err end

        local status = result.passed and 'passed' or 'rejected'
        mdt.revisions.save(a, 'bill', id, nil, { summary = result.passed and 'Vote closed: passed' or 'Vote closed: rejected', changes = { status = { 'vote', status } } })
        mdt.audit.log(a, { action = 'bills.decide', record = { type = 'bill', id = id }, details = result })
        changed(id)
        notifyBill(bill.created_by, bill, result.passed and ('Bill passed: %s'):format(bill.title) or ('Bill rejected: %s'):format(bill.title))
        return result
    end

    -- A qualifying job must supply both the selected role and the right to
    -- vote on this bill. Resolve all jobs before counting a person once.
    local function electorateOf(env, input, quorum, handover)
        if not input then return nil, 'too_many_voters' end
        local list = {}
        local preview = { eligible = 0, needed = 1, outside = 0, noView = 0, noVote = 0, overLimit = 0 }
        local dept = env and mdt.directory.get(env.department)
        local role, people
        if not dept then return nil, 'no_voters' end
        if input.mode == 'permission' then
            if not handover or not dept.roleBased or not shared.COURT[dept.type] or input.department ~= dept.id then
                return nil, 'no_voters'
            end
        elseif input.mode == 'role' then
            role = input.role and mdt.directory.role(input.role)
            if not role or role.department ~= dept.id then
                preview.invalidRole = true
                return list, preview
            end
        else
            people = input.people or {}
            preview.outside = #people
        end

        local snapshots, err = mdt.members.jobSnapshots(dept.id, people)
        if err then return nil, err end
        for cid, jobs in pairs(snapshots) do
            if people then preview.outside = preview.outside - 1 end
            local excluded
            for _, candidate in ipairs(jobs) do
                local m = candidate.memberships[dept.id]
                if m and (not role or (dept.roleBased and m.roles[role.id]) or (not dept.roleBased and m.rank >= role.rank)) then
                    if not mdt.access.permitsSnapshot(candidate, 'bills.view', env) then
                        excluded = excluded or 'noView'
                    elseif not mdt.access.permitsSnapshot(candidate, 'bills.vote', env) then
                        excluded = 'noVote'
                    else
                        list[#list + 1] = cid
                        excluded = nil
                        break
                    end
                end
            end
            if excluded then preview[excluded] = preview[excluded] + 1 end
        end
        table.sort(list)
        preview.overLimit = math.max(0, #list - MAX_VOTERS)
        while #list > MAX_VOTERS do list[#list] = nil end
        preview.eligible = #list
        preview.needed = quorumNeeded(#list, quorum)
        return list, preview
    end

    local function savedVoters(bill)
        local voters = validate.json(bill.voters, {})
        if type(voters) == 'table' and voters.mode == 'permission' then return voters end
        return cleanVoters(voters)
    end

    -- Only editors can try a proposed selection. Reviewers see aggregate
    -- counts for the saved rules, including Justice's handover audience.
    mdt.callback('legislation.previewVoters', { read = true, perm = 'bills.view', cost = 2 }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local env = mdt.records.envelope('bill', id)
        if not env or not mdt.can(a, 'bills.view', env, shared.SILENT) then return nil, 'restricted' end
        local bill = loadBill(id)
        if not bill or (bill.status ~= 'draft' and bill.status ~= 'review') then return nil, 'bad_status' end
        local draft = bill.status == 'draft'
        if not mdt.can(a, draft and 'bills.edit' or 'bills.review', env, shared.SILENT) then return nil, 'no_permission' end
        if bill.draft_revision ~= validate.int(data.revision, 1) then return nil, 'revision_conflict' end
        local input, quorum = savedVoters(bill), bill.quorum
        if draft then
            if data.voters ~= nil then input = cleanVoters(data.voters) end
            if data.quorum ~= nil then quorum = validate.int(data.quorum, 0, 100) end
            if not quorum then return nil, 'bad_settings' end
        end
        local list, preview = electorateOf(env, input, quorum, bill.origin ~= nil)
        if not list then return nil, preview end
        return preview
    end)

    ---Text with something in it: words, or at least one reference chip.
    local function hasText(html)
        if type(html) ~= 'string' then return false end
        if html:find('data%-ref%-type=') then return true end
        return (html:gsub('<[^>]*>', ''):gsub('&nbsp;', ' ')):find('%S') ~= nil
    end

    ---Opens the vote holding the bill and its document rooms: what the rooms accepted is saved first, then the
    ---bill is re-read and its text frozen in the same step as the status change. Edits after this never reach
    ---the law, and a bill with no text (or text this actor cannot read) is refused.
    local function openVote(a, id, from, action, revision)
        local bill, list
        local ok, err = mdt.docs.lock('bill', id, function()
            bill = loadBill(id)
            if not bill or bill.status ~= from then return nil, 'bad_status' end
            if bill.draft_revision ~= revision then return nil, 'revision_conflict' end
            if not mdt.docs.canRead(a, mdt.docs.type('legislation.bill'), id) then return nil, 'restricted' end
            local html = mdt.docs.html(a, 'legislation.bill', id)
            if not hasText(html) then return nil, 'empty_text' end
            -- The document lock already holds the record lock. Rebuild the
            -- statement inside check so policy retries also refresh eligibility.
            local statements = { {} }
            return mdt.records.update(a, 'bill', id, statements, { action = action, check = function(_, env)
                local preview
                list, preview = electorateOf(env, savedVoters(bill), bill.quorum, bill.origin ~= nil)
                if not list then return false, preview end
                if #list < preview.needed then return false, 'no_voters' end
                statements[1] = statusUpdate(id, from, 'vote', {
                    { 'electorate', json.encode(list) }, { 'vote_html', html }, { 'vote_opened_at', nil, 'NOW()' },
                    { 'vote_deadline', bill.vote_hours, 'DATE_ADD(NOW(), INTERVAL ? HOUR)' },
                })
                return true
            end })
        end)
        if not ok then return nil, err end
        recordStep(a, id, from, 'vote', 'Vote opened')
        for _, cid in ipairs(list) do notifyBill(cid, bill, ('Vote open: %s'):format(bill.title)) end
        return true
    end

    shared.tally = tally
    shared.statusUpdate = statusUpdate
    shared.recordStep = recordStep
    shared.notifyBill = notifyBill
    shared.outcome = outcome
    shared.contains = contains
    shared.statusIs = statusIs
    shared.setStatus = setStatus
    shared.decide = decide
    shared.hasText = hasText
    shared.openVote = openVote
end
