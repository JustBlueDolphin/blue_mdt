return function(shared)
    local mdt = shared.mdt
    local READER_ROLES = shared.READER_ROLES
    local contains = shared.contains
    local SILENT = shared.SILENT
    local readers = shared.readers

    local function partyStatements(recordType, id, parties)
        local out = { { query = 'DELETE FROM blue_mdt_courts_parties WHERE record_type = ? AND record_id = ?', values = { recordType, id } } }
        for _, p in ipairs(parties) do
            out[#out + 1] = {
                query = 'INSERT INTO blue_mdt_courts_parties (record_type, record_id, citizenid, role, name, attendance) VALUES (?, ?, ?, ?, ?, ?)',
                values = { recordType, id, p.citizenid, p.role, p.name, p.attendance },
            }
        end
        return out
    end

    local function partiesOf(recordType, id)
        return MySQL.query.await('SELECT citizenid, role, name, attendance FROM blue_mdt_courts_parties WHERE record_type = ? AND record_id = ? ORDER BY role, name', { recordType, id }) or {}
    end

    local function partyKeys(parties)
        local out = {}
        for i, p in ipairs(parties) do out[i] = p.citizenid .. ':' .. p.role end
        table.sort(out)
        return out
    end

    ---May the actor attach an ACL to a record its primary department creates?
    local function mayAcl(a, permission)
        return a.superadmin or contains(mdt.granting(a, permission), a.primary)
    end

    ---Who the party roles added to the record's ACL (sql/003.sql). Only these entries leave with the party.
    local function partyGrants(recordType, id)
        local out = {}
        for _, row in ipairs(MySQL.query.await('SELECT citizenid FROM blue_mdt_courts_party_acl WHERE record_type = ? AND record_id = ?', { recordType, id }) or {}) do
            out[row.citizenid] = true
        end
        return out
    end

    ---Foundation onAccess hook: anyone an access save takes off the ACL loses their party mark, so a later
    ---manual re-add through Access is independent and survives the party leaving (review 3, N2).
    local function accessMarks(recordType)
        return function(id, before, after)
            local kept, out = {}, {}
            for _, cid in ipairs(after.people or {}) do kept[cid] = true end
            for _, cid in ipairs(before.people or {}) do
                if not kept[cid] then
                    out[#out + 1] = { query = 'DELETE FROM blue_mdt_courts_party_acl WHERE record_type = ? AND record_id = ? AND citizenid = ?', values = { recordType, id, cid } }
                end
            end
            return out
        end
    end

    local function grantStatements(recordType, id, added, dropped)
        local out = {}
        for _, cid in ipairs(dropped or {}) do
            out[#out + 1] = { query = 'DELETE FROM blue_mdt_courts_party_acl WHERE record_type = ? AND record_id = ? AND citizenid = ?', values = { recordType, id, cid } }
        end
        for _, cid in ipairs(added or {}) do
            out[#out + 1] = { query = 'INSERT IGNORE INTO blue_mdt_courts_party_acl (record_type, record_id, citizenid) VALUES (?, ?, ?)', values = { recordType, id, cid } }
        end
        return out
    end

    ---Named readers that follow the parties. A party change adds the new reader-role parties and removes the ones
    ---who left or now hold a role that does not read (an attorney changed to defendant), so nobody keeps reading a
    ---case they are no longer on. Only entries the party role added leave (`granted`, from partyGrants): a reader
    ---also granted through Access or discovery keeps that grant.
    ---@return table? acl the new ACL, nil when it does not change
    ---@return boolean removes someone loses access
    ---@return boolean adds someone gains access
    ---@return string[] added readers the party roles add now
    ---@return string[] dropped departing readers whose party grant ends
    local function partyAcl(env, before, after, granted)
        granted = granted or {}
        local acl = env and env.acl or {}
        local leaving, wanted = {}, readers(after)
        for _, cid in ipairs(readers(before)) do leaving[cid] = true end
        for _, cid in ipairs(wanted) do leaving[cid] = nil end
        local dropped = {}
        for cid in pairs(leaving) do if granted[cid] then dropped[#dropped + 1] = cid end end
        local people, added, removes = {}, {}, false
        for _, cid in ipairs(acl.people or {}) do
            if leaving[cid] and granted[cid] then removes = true else people[#people + 1] = cid end
        end
        for _, cid in ipairs(wanted) do
            if not contains(people, cid) then people[#people + 1] = cid; added[#added + 1] = cid end
        end
        if not removes and #added == 0 then return nil, false, false, added, dropped end
        return { departments = acl.departments, roles = acl.roles, minRank = acl.minRank, people = #people > 0 and people or nil }, removes, #added > 0, added, dropped
    end

    ---Applies the party change to the ACL, then runs `write` (the checked update), both under the record's lock
    ---(the caller holds it). Losing a reader needs `<resource>.access`: without it the change is refused, never
    ---applied with the reader kept. Gaining one without it skips the grant (the caller says so). Provenance rows
    ---are appended to `statements`, so they commit in write's transaction.
    ---@return boolean? ok, string|boolean? errorOrSkipped
    local function withParties(a, recordType, id, accessPerm, before, after, statements, write)
        local env = mdt.records.envelope(recordType, id)
        if not env then return nil, 'not_found' end
        local granted = partyGrants(recordType, id)
        local acl, removes, _, added, dropped = partyAcl(env, before, after, granted)
        local mayAccess = acl ~= nil and (mdt.can(a, accessPerm, { type = recordType, id = id }, SILENT))
        if acl and removes and not mayAccess then return nil, 'needs_access' end
        if acl and mayAccess then
            local set, why = mdt.access.setAccess(a, recordType, id, { acl = acl })
            if not set then return nil, why or 'no_permission' end
        end
        for _, s in ipairs(grantStatements(recordType, id, (acl and mayAccess) and added or nil, dropped)) do statements[#statements + 1] = s end
        local ok, err = write()
        if not ok then
            -- Put the readers back as they were: the parties did not change. The setAccess above dropped the leaving
            -- readers' party marks (onAccess), so restore those too, or a retry would treat them as hand grants.
            if acl and mayAccess then
                mdt.access.setAccess(a, recordType, id, { acl = env.acl or {} })
                local marks = {}
                for cid in pairs(granted) do marks[#marks + 1] = cid end
                if #marks > 0 then MySQL.transaction.await(grantStatements(recordType, id, marks)) end
            end
            return nil, err
        end
        return true, acl ~= nil and not mayAccess
    end

    ---Adds named readers to an existing record's ACL (never removes anyone). setAccess checks `<resource>.access`
    ---(and `.seal` on sealed records) under the record lock.
    ---@return boolean? added, string? error
    local function addReaders(a, recordType, id, people)
        local env = mdt.records.envelope(recordType, id)
        if not env then return nil, 'not_found' end
        local acl = env.acl or {}
        local merged, missing = {}, false
        for _, cid in ipairs(acl.people or {}) do merged[#merged + 1] = cid end
        for _, cid in ipairs(people) do
            if not contains(merged, cid) then merged[#merged + 1] = cid; missing = true end
        end
        if missing then
            local ok, err = mdt.access.setAccess(a, recordType, id, {
                acl = { departments = acl.departments, roles = acl.roles, minRank = acl.minRank, people = merged },
            })
            if not ok then return ok, err end
        end
        -- Granted in their own right now: a later party removal leaves this grant alone.
        for _, cid in ipairs(people) do
            MySQL.update.await('DELETE FROM blue_mdt_courts_party_acl WHERE record_type = ? AND record_id = ? AND citizenid = ?', { recordType, id, cid })
        end
        return true
    end

    -- Lawyers (a Defense department, type `lawyer`, is their primary) work only in cases they are on: they read
    -- what names them, and file only where they are a current reader-role party. Their filings are restricted to
    -- the parties and the court that owns the case, never to the whole Defense department.
    local function isLawyer(a)
        if a.superadmin then return false end
        local dept = a.primary and mdt.directory.get(a.primary)
        return dept ~= nil and dept.type == 'lawyer'
    end

    ---Is `cid` a current reader-role party (prosecutor, attorney, judge, officer) of the record?
    local function isParty(recordType, id, cid)
        return MySQL.scalar.await('SELECT 1 FROM blue_mdt_courts_parties WHERE record_type = ? AND record_id = ? AND citizenid = ? AND role IN (?) LIMIT 1',
            { recordType, id, cid, READER_ROLES }) ~= nil
    end

    ---May a lawyer file in this case number? Only a new case, or one where they are a reader-role party on a document.
    local function mayFileInCase(caseNo, cid)
        if not MySQL.scalar.await('SELECT 1 FROM blue_mdt_courts_docs WHERE case_no = ? LIMIT 1', { caseNo }) then return true end
        return MySQL.scalar.await([[SELECT 1 FROM blue_mdt_courts_parties p JOIN blue_mdt_courts_docs d ON p.record_type = 'court_doc' AND p.record_id = d.id
        WHERE d.case_no = ? AND p.citizenid = ? AND p.role IN (?) LIMIT 1]], { caseNo, cid, READER_ROLES }) ~= nil
    end

    ---A hearing time as text (notifications, chips): UTC, labelled, so no reader takes it for their own zone.
    local function utc(at) return os.date('!%Y-%m-%d %H:%M UTC', at) end

    local function notifyAll(cids, n)
        local sent = {}
        for _, cid in ipairs(cids) do
            if not sent[cid] then sent[cid] = true; mdt.notify.send(cid, n) end
        end
    end

    -- Record-scoped: only actors who may view that document/hearing learn its id (records review 3, N2).
    local function docChanged(id) mdt.broadcastRecord('court_doc', id, 'courts.changed', { id = id }) end
    local function hearingChanged(id) mdt.broadcastRecord('hearing', id, 'hearings.changed', { id = id }) end

    shared.partyStatements = partyStatements
    shared.partiesOf = partiesOf
    shared.partyKeys = partyKeys
    shared.mayAcl = mayAcl
    shared.accessMarks = accessMarks
    shared.grantStatements = grantStatements
    shared.partyAcl = partyAcl
    shared.withParties = withParties
    shared.addReaders = addReaders
    shared.isLawyer = isLawyer
    shared.isParty = isParty
    shared.mayFileInCase = mayFileInCase
    shared.utc = utc
    shared.notifyAll = notifyAll
    shared.docChanged = docChanged
    shared.hearingChanged = hearingChanged
end
