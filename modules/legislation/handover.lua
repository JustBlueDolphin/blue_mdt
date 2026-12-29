-- City Hall (department type `civil`) drafts, justice decides. Submitting makes the bill justice's own in the same
-- step, so review, vote, signature, lists and the start page need no rule of their own; City Hall keeps reading it.
-- Sent back, it is City Hall's draft again, exactly as it was, and justice no longer sees it.
return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local COURT = shared.COURT
    local loadBill = shared.loadBill
    local statusIs = shared.statusIs
    local statusUpdate = shared.statusUpdate
    local recordStep = shared.recordStep
    local notifyBill = shared.notifyBill

    local function isCityHall(id)
        local env = mdt.records.envelope('bill', id)
        local dept = env and mdt.directory.get(env.department)
        return dept ~= nil and dept.type == 'civil'
    end

    -- Only justice sets this audience. With no configured role, a converted
    -- department uses its voting permission when the vote opens.
    local function justice(settings)
        local role = settings.voterRole and mdt.directory.role(settings.voterRole)
        local dept = role and mdt.directory.get(role.department)
        if dept and COURT[dept.type] then return dept.id, { mode = 'role', role = role.id } end
        for _, d in ipairs(mdt.directory.summary()) do
            if COURT[d.type] then
                local court = mdt.directory.get(d.id)
                local voters = { mode = 'permission', department = d.id }
                if court.roleBased and court.everyone and court.everyone['bills.vote'] then return d.id, voters end
                for _, r in ipairs(court.roles) do
                    local may = r.effective['bills.vote']
                    if may or (r.admin and may ~= false) then
                        if court.roleBased then return d.id, voters end
                        -- Legacy departments still start at the lowest voting rank.
                        return d.id, { mode = 'role', role = r.id }
                    end
                end
            end
        end
    end

    local function moveTo(id, department, visibility, acl)
        return { query = "UPDATE blue_mdt_records SET department_id = ?, visibility = ?, acl = ? WHERE record_type = 'bill' AND record_id = ?",
            values = { department, visibility, json.encode(acl), id } }
    end

    local function handOver(a, id, settings, revision)
        local ok, err = mdt.docs.lock('bill', id, function()
            local env = mdt.records.envelope('bill', id)
            if not env then return nil, 'not_found' end
            if mdt.access.guarded(env) then return nil, 'bill_restricted' end
            local department, voters = justice(settings)
            if not department then return nil, 'no_justice' end
            -- Justice is listed too: a list without the owner would shut its members out if a judge restricts the bill.
            local acl, listed = {}, { env.department, department }
            for k, v in pairs(env.acl) do acl[k] = v end
            for _, dept in ipairs(env.acl.departments or {}) do
                if dept ~= env.department and dept ~= department then listed[#listed + 1] = dept end
            end
            acl.departments = listed
            return mdt.records.update(a, 'bill', id, {
                statusUpdate(id, 'draft', 'review', {
                    { 'origin', json.encode({ department = env.department, visibility = env.visibility, acl = env.acl }) },
                    { 'voters', json.encode(voters) },
                    { 'quorum', settings.quorum }, { 'majority', settings.majority }, { 'vote_hours', settings.voteHours },
                }),
                moveTo(id, department, env.visibility, acl),
            }, { check = statusIs(id, 'draft', nil, revision) })
        end)
        if not ok then return nil, err end
        recordStep(a, id, 'draft', 'review', 'Sent to justice for review')
        return true
    end

    local function sendBack(a, id, reason, revision)
        reason = validate.text(reason, 500)
        if not reason then return nil, 'reason_required' end
        local bill
        local ok, err = mdt.docs.lock('bill', id, function()
            bill = loadBill(id)
            local origin = validate.json(bill and bill.origin, {})
            if not mdt.directory.get(origin.department) then return nil, 'bad_status' end
            return mdt.records.update(a, 'bill', id, {
                statusUpdate(id, 'review', 'draft', { { 'return_reason', reason }, { 'origin', nil, 'NULL' } }),
                moveTo(id, origin.department, origin.visibility, origin.acl),
            }, { action = 'review', check = statusIs(id, 'review', nil, revision) })
        end)
        if not ok then return nil, err end
        recordStep(a, id, 'review', 'draft', 'Sent back by justice')
        notifyBill(bill.created_by, bill, ('Bill sent back: %s'):format(bill.title))
        return true
    end

    shared.isCityHall = isCityHall
    shared.handOver = handOver
    shared.sendBack = sendBack
end
