return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local announce = shared.announce
    local DOC_KINDS = shared.DOC_KINDS
    local JUDICIAL = shared.JUDICIAL
    local COURT = shared.COURT
    local DOC_STATUS = shared.DOC_STATUS
    local RULED = shared.RULED
    local VISIBILITY = shared.VISIBILITY
    local newId = shared.newId
    local label = shared.label
    local SILENT = shared.SILENT
    local cleanCase = shared.cleanCase
    local cleanParties = shared.cleanParties
    local readers = shared.readers
    local cleanLinks = shared.cleanLinks
    local cleanAttachments = shared.cleanAttachments
    local partyStatements = shared.partyStatements
    local partiesOf = shared.partiesOf
    local partyKeys = shared.partyKeys
    local mayAcl = shared.mayAcl
    local grantStatements = shared.grantStatements
    local withParties = shared.withParties
    local isLawyer = shared.isLawyer
    local isParty = shared.isParty
    local mayFileInCase = shared.mayFileInCase
    local notifyAll = shared.notifyAll
    local docChanged = shared.docChanged
    local textEditable = shared.textEditable

    local DOC_FIELDS <const> = [[id, kind, title, status, case_no, parent_id, warrant_id, links, attachments, filed_by, filed_name,
    decided_name, decided_note, UNIX_TIMESTAMP(decided_at) AS decidedAt, UNIX_TIMESTAMP(created_at) AS createdAt, UNIX_TIMESTAMP(updated_at) AS updatedAt]]

    local function loadDoc(id)
        return MySQL.single.await('SELECT ' .. DOC_FIELDS .. ' FROM blue_mdt_courts_docs WHERE id = ?', { id })
    end

    -- A judge grants or denies what any department files, when they may read it and did not file it themselves.
    local system = mdt.system()
    local WAITING <const> = { filed = true, pending = true }
    local function mayDecide(a, doc)
        if JUDICIAL[doc.kind] or not WAITING[doc.status] then return false, 'bad_status' end
        if not mdt.access.heldBy(a, 'court.rule', COURT) or not mdt.can(a, 'court.view', { type = 'court_doc', id = doc.id }, SILENT) then return false, 'no_permission' end
        if doc.filed_by == a.citizenid then return false, 'own_filing' end
        return true
    end

    local function warrantRef(a, kind, value, current)
        if kind ~= 'warrant' or value == nil then return current end
        if value == '' then return nil end
        local def = mdt.records.type('warrant')
        local id = def and validate.id(value)
        if not id then return nil, 'bad_warrant' end
        if id ~= current and not mdt.can(a, def.permission .. '.view', { type = 'warrant', id = id }, SILENT) then return nil, 'bad_warrant' end
        return id
    end

    -- Lists and records (MDT).
    mdt.callback('courts.docs', { read = true, perm = 'court.view' }, function(a, data)
        local page = validate.page(data, 25)
        local query = validate.text(data.query, 64, true) or ''
        local like = validate.like(query)
        local kind = validate.enum(data.kind, DOC_KINDS) or ''
        local status = validate.enum(data.status, DOC_STATUS) or ''
        local caseNo = cleanCase(data.caseNo) or ''
        local mine = validate.bool(data.mine) and 1 or 0
        -- A police record can keep its link after the court assigns a different case number.
        local matchCase, caseOrLink = "(? = '' OR d.case_no = ?)", caseNo
        if data.linkedRecord ~= nil then
            local source = data.linkedRecord
            if type(source) ~= 'table' or (source.type ~= 'report' and source.type ~= 'case') then return nil, 'bad_link' end
            local id, def = validate.id(source.id), mdt.records.type(source.type)
            local link = { type = source.type, id = id }
            if not id or not def or not mdt.can(a, def.permission .. '.view', link, SILENT) then return nil, 'bad_link' end
            matchCase, caseOrLink = '(d.case_no = ? OR JSON_CONTAINS(d.links, ?))', json.encode(link)
        end
        local where, policy = mdt.sqlFilter(a, 'court.view', 'court_doc', 'r')
        local base = [[ FROM blue_mdt_courts_docs d JOIN blue_mdt_records r ON r.record_type = 'court_doc' AND r.record_id = d.id
        WHERE (? = '' OR d.title LIKE ? OR d.id LIKE ? OR d.case_no LIKE ?) AND (? = '' OR d.kind = ?) AND (? = '' OR d.status = ?) AND ]] .. matchCase .. [[
        AND (? = 0 OR EXISTS (SELECT 1 FROM blue_mdt_courts_parties p WHERE p.record_type = 'court_doc' AND p.record_id = d.id AND p.citizenid = ?)) AND ]] .. where
        local params = { query, like, like, like, kind, kind, status, status, caseNo, caseOrLink, mine, a.citizenid }
        for _, v in ipairs(policy) do params[#params + 1] = v end
        local total = MySQL.scalar.await('SELECT COUNT(*)' .. base, params) or 0
        params[#params + 1], params[#params + 2] = page.perPage, page.offset
        local rows = MySQL.query.await([[SELECT d.id, d.kind, d.title, d.status, d.case_no AS caseNo, d.filed_name AS filedBy, r.visibility,
        UNIX_TIMESTAMP(d.created_at) AS createdAt, UNIX_TIMESTAMP(d.updated_at) AS updatedAt]] .. base .. ' ORDER BY d.updated_at DESC LIMIT ? OFFSET ?', params) or {}
        return validate.pageResult(mdt.filter(a, 'court.view', 'court_doc', rows), total, page)
    end)

    mdt.callback('courts.doc', { read = true, perm = 'court.view' }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local target = { type = 'court_doc', id = id }
        local ok, reason = mdt.can(a, 'court.view', target)
        if not ok then return nil, reason == 'not_found' and 'not_found' or 'restricted' end

        local doc = loadDoc(id)
        if not doc then return nil, 'not_found' end
        local parties = partiesOf('court_doc', id)
        local discovery = MySQL.query.await([[SELECT id, requested_by AS requestedBy, requested_name AS requestedName, request, items, status, decided_name AS decidedBy,
        UNIX_TIMESTAMP(decided_at) AS decidedAt, note, result, UNIX_TIMESTAMP(created_at) AS createdAt FROM blue_mdt_courts_discovery WHERE doc_id = ? ORDER BY id DESC LIMIT 50]], { id }) or {}
        local caseNo = doc.case_no or ''
        local related = MySQL.query.await([[SELECT id, kind, title, status, UNIX_TIMESTAMP(created_at) AS createdAt FROM blue_mdt_courts_docs
        WHERE id <> ? AND ((? <> '' AND case_no = ?) OR parent_id = ? OR id = ?) ORDER BY created_at LIMIT 50]], { id, caseNo, caseNo, id, doc.parent_id or '' }) or {}
        related = mdt.filter(a, 'court.view', 'court_doc', related)
        local hearings = {}
        if mdt.can(a, 'hearings.view', nil, SILENT) then
            hearings = MySQL.query.await([[SELECT id, kind, title, status, courtroom, UNIX_TIMESTAMP(starts_at) AS startsAt FROM blue_mdt_courts_hearings
            WHERE doc_id = ? OR (? <> '' AND case_no = ?) ORDER BY starts_at LIMIT 50]], { id, caseNo, caseNo }) or {}
            hearings = mdt.filter(a, 'hearings.view', 'hearing', hearings)
        end
        local tags = mdt.tags.of('court_doc', id)
        local env = mdt.records.envelope('court_doc', id)
        local lawyer = isLawyer(a)
        local party = isParty('court_doc', id, a.citizenid)
        local request = (mdt.can(a, 'court.request', target, SILENT)) or ((mdt.can(a, 'court.request', nil, SILENT)) and party)

        if not mdt.can(a, 'court.view', target, SILENT) then return nil, 'restricted' end

        for _, d in ipairs(discovery) do
            d.items = validate.json(d.items, {})
            d.result = validate.json(d.result, nil)
        end
        local function may(p) return (mdt.can(a, p, target, SILENT)) end
        local judicial = JUDICIAL[doc.kind] == true
        local editable = may('court.edit') and (not judicial or may('court.rule'))
        return {
            id = doc.id, kind = doc.kind, title = doc.title, status = doc.status, caseNo = doc.case_no, parentId = doc.parent_id, warrantId = doc.warrant_id,
            links = validate.json(doc.links, {}), attachments = validate.json(doc.attachments, {}), filedBy = doc.filed_name,
            createdAt = doc.createdAt, updatedAt = doc.updatedAt, parties = parties, discovery = discovery, related = related, hearings = hearings,
            tags = tags, visibility = env and env.visibility or 'internal', judicial = judicial,
            decision = doc.decidedAt and { by = doc.decided_name, at = doc.decidedAt, note = doc.decided_note } or nil,
            can = {
                grant = (mayDecide(a, doc)),
                edit = editable,
                text = may('court.edit') and textEditable(a, doc.kind, doc.status, id),
                -- The rights records.setTags asks for: tags decide who may read.
                tags = editable and may('court.access') and (not env or env.visibility ~= 'sealed' or may('court.seal')),
                rule = may('court.rule') and mdt.access.heldBy(a, 'court.rule', COURT),
                delete = may('court.delete'),
                file = (mdt.can(a, 'court.create', nil, SILENT)) and (not lawyer or party),
                request = request,
                decide = may('court.discovery'),
                schedule = (mdt.can(a, 'hearings.create', nil, SILENT)) and mdt.access.heldBy(a, 'hearings.create', COURT),
            },
        }
    end)

    local function docSnapshot(d)
        return { title = d.title, status = d.status, caseNo = d.caseNo, warrant = d.warrant, parties = d.parties, links = d.links, attachments = d.attachments }
    end

    mdt.callback('courts.fileDoc', { perm = 'court.create', maxBytes = 24 * 1024 }, function(a, data)
        local kind = validate.enum(data.kind, DOC_KINDS)
        local title = validate.text(data.title, 160)
        local status = validate.enum(data.status or 'draft', DOC_STATUS)
        local visibility = validate.enum(data.visibility or 'internal', VISIBILITY)
        if not kind or not title or not status or not visibility then return nil, 'bad_request' end
        -- Grants and denials must go through decide, including for judges in the filing department.
        if status == 'granted' or status == 'denied' then return nil, 'no_permission' end
        -- Judicial kinds and rulings need court.rule in the department that will own the filing.
        local judicial = JUDICIAL[kind] or RULED[status]
        if judicial and not (mayAcl(a, 'court.rule') and mdt.access.heldBy(a, 'court.rule', COURT)) then return nil, 'no_permission' end
        if visibility == 'public' and status == 'draft' then return nil, 'no_permission' end

        local lawyer = isLawyer(a)
        local caseNo, err = cleanCase(data.caseNo)
        if err then return nil, err end
        local parentId, parentEnv
        if data.parentId ~= nil and data.parentId ~= '' then
            parentId = validate.id(data.parentId)
            if not parentId or not mdt.can(a, 'court.view', { type = 'court_doc', id = parentId }) then return nil, 'bad_parent' end
            local parent = loadDoc(parentId)
            if not parent then return nil, 'bad_parent' end
            if lawyer then
                if not isParty('court_doc', parentId, a.citizenid) then return nil, 'not_party' end
                caseNo = parent.case_no
            else
                caseNo = caseNo or parent.case_no
            end
            parentEnv = mdt.records.envelope('court_doc', parentId)
        elseif lawyer and caseNo and not mayFileInCase(caseNo, a.citizenid) then
            return nil, 'not_party'
        end
        local warrant, werr = warrantRef(a, kind, data.warrantId, nil)
        if werr then return nil, werr end
        local parties, perr = cleanParties(data.parties or {})
        if not parties then return nil, perr end
        local links, lerr = cleanLinks(a, data.links, nil)
        if not links then return nil, lerr end
        local attachments, aerr = cleanAttachments(data.attachments, nil)
        if not attachments then return nil, aerr end

        -- Named readers, and the court that owns the case document this one is filed in. A lawyer's filing is
        -- restricted to them: other Defense members do not read it.
        if lawyer and visibility == 'internal' then visibility = 'restricted' end
        local people = readers(parties)
        local acl = { people = #people > 0 and people or nil }
        if parentEnv and parentEnv.department and parentEnv.department ~= a.primary then acl.departments = { parentEnv.department } end
        local wantsAcl = acl.people ~= nil or acl.departments ~= nil
        local withAcl = wantsAcl and mayAcl(a, 'court.access')

        -- Re-checked under the new record's lock, right before the transaction.
        local function stillAllowed(actor)
            if judicial and not (mayAcl(actor, 'court.rule') and mdt.access.heldBy(actor, 'court.rule', COURT)) then return false, 'no_permission' end
            if lawyer and parentId and not isParty('court_doc', parentId, actor.citizenid) then return false, 'not_party' end
            return true
        end

        local ok, id
        for _ = 1, 3 do
            id = newId(DOC_KINDS[kind])
            local statements = {
                { query = [[INSERT INTO blue_mdt_courts_docs (id, kind, title, status, case_no, parent_id, warrant_id, links, attachments, filed_by, filed_name)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)]], values = { id, kind, title, status, caseNo, parentId, warrant, json.encode(links), json.encode(attachments), a.citizenid, a.name } },
            }
            for _, s in ipairs(partyStatements('court_doc', id, parties)) do statements[#statements + 1] = s end
            if withAcl then for _, s in ipairs(grantStatements('court_doc', id, people)) do statements[#statements + 1] = s end end
            ok, err = mdt.records.create(a, 'court_doc', id, statements, { visibility = visibility, acl = withAcl and acl or nil, check = stillAllowed })
            if err ~= 'already_exists' then break end
        end
        if not ok then return nil, err end

        mdt.revisions.save(a, 'court_doc', id, docSnapshot({ title = title, status = status, caseNo = caseNo, warrant = warrant, parties = partyKeys(parties), links = links, attachments = attachments }), { summary = ('Filed %s'):format(kind) })
        mdt.audit.log(a, { action = 'court.create', record = { type = 'court_doc', id = id }, details = { kind = kind, visibility = visibility } })
        -- A draft is nobody's news yet: it is told and announced when it is filed (courts.updateDoc).
        if status ~= 'draft' then
            notifyAll(people, { kind = 'approval', title = ('%s filed'):format(label(kind)), protected = { doc = 'courts.body', id = id } })
            announce.emit('court.filed', { type = 'court_doc', id = id }, { kind = kind, caseNo = caseNo })
        end
        docChanged(id)
        return { id = id, aclSkipped = wantsAcl and not withAcl }
    end)

    mdt.callback('courts.updateDoc', { perm = 'court.edit', maxBytes = 24 * 1024 }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local target = { type = 'court_doc', id = id }
        if not mdt.can(a, 'court.view', target) then return nil, 'restricted' end

        -- Everything is read and written holding the document and its live text: a status change that ends text
        -- editing (filing, a ruling) and the readers' ACL change land in one step, and open editors are rechecked.
        local result
        local ok, err = mdt.docs.lock('court_doc', id, function()
            local doc = loadDoc(id)
            if not doc then return nil, 'not_found' end
            local previousParties = partiesOf('court_doc', id)
            local title = data.title == nil and doc.title or validate.text(data.title, 160)
            local status = data.status == nil and doc.status or validate.enum(data.status, DOC_STATUS)
            if not title or not status then return nil, 'bad_request' end
            -- Judicial documents, rulings (to or from granted/denied/issued) and reopening a filed document as a
            -- draft are a judge's: the checked update names `rule` (court.rule) instead of `edit`.
            if data.expectedStatus and data.expectedStatus ~= doc.status then return nil, 'bad_status' end
            local moved = status ~= doc.status
            if moved and (status == 'granted' or status == 'denied') then return nil, 'no_permission' end
            local ruling = JUDICIAL[doc.kind] or (moved and (RULED[status] or RULED[doc.status] or status == 'draft'))
            local action = ruling and 'rule' or nil
            if not mdt.can(a, ruling and 'court.rule' or 'court.edit', target) or ruling and not mdt.access.heldBy(a, 'court.rule', COURT) then return nil, 'no_permission' end
            -- Both directions are protected by the lock shared with Access. A legacy
            -- public draft must be unpublished before filing or it would reappear.
            if moved and (status == 'draft' or doc.status == 'draft') then
                local env = mdt.records.envelope('court_doc', id)
                if not env then return nil, 'not_found' end
                if env.visibility == 'public' then return nil, 'unpublish_first' end
            end

            local caseNo, cerr = doc.case_no, nil
            if data.caseNo ~= nil then caseNo, cerr = cleanCase(data.caseNo) end
            if cerr then return nil, cerr end
            local warrant, werr = warrantRef(a, doc.kind, data.warrantId, doc.warrant_id)
            if werr then return nil, werr end
            local parties, perr = previousParties, nil
            if data.parties ~= nil then parties, perr = cleanParties(data.parties, previousParties) end
            if not parties then return nil, perr end
            local links, lerr = cleanLinks(a, data.links, validate.json(doc.links, {}))
            if not links then return nil, lerr end
            local attachments, aerr = cleanAttachments(data.attachments, validate.json(doc.attachments, {}))
            if not attachments then return nil, aerr end

            local before = docSnapshot({ title = doc.title, status = doc.status, caseNo = doc.case_no, warrant = doc.warrant_id, parties = partyKeys(previousParties), links = validate.json(doc.links, {}), attachments = validate.json(doc.attachments, {}) })
            local after = docSnapshot({ title = title, status = status, caseNo = caseNo, warrant = warrant, parties = partyKeys(parties), links = links, attachments = attachments })
            local changes = mdt.audit.diff(before, after)
            if not changes then result = { id = id }; return true end

            local statements = {
                { query = 'UPDATE blue_mdt_courts_docs SET title = ?, status = ?, case_no = ?, warrant_id = ?, links = ?, attachments = ? WHERE id = ?',
                    values = { title, status, caseNo, warrant, json.encode(links), json.encode(attachments), id } },
            }
            if moved and doc.decidedAt then
                statements[#statements + 1] = {
                    query = 'UPDATE blue_mdt_courts_docs SET decided_by = NULL, decided_name = NULL, decided_at = NULL, decided_note = NULL WHERE id = ?',
                    values = { id },
                }
            end
            if changes.parties then
                for _, s in ipairs(partyStatements('court_doc', id, parties)) do statements[#statements + 1] = s end
            end
            local function write() return mdt.records.update(a, 'court_doc', id, statements, { action = action }) end
            local done, skipped
            if changes.parties then done, skipped = withParties(a, 'court_doc', id, 'court.access', previousParties, parties, statements, write)
            else done, skipped = write() end
            if not done then return nil, skipped end
            result = { id = id, aclSkipped = skipped == true, changes = changes, after = after, status = status, parties = parties, kind = doc.kind }
            return true
        end)
        if not ok then return nil, err end
        if not result.changes then return { id = id } end

        local changes = result.changes
        mdt.revisions.save(a, 'court_doc', id, result.after, { summary = changes.status and ('Status: %s'):format(result.status) or 'Edited' })
        mdt.audit.log(a, { action = 'court.edit', record = target, details = changes })
        if changes.status then
            notifyAll(readers(result.parties), { kind = 'approval', title = ('%s %s'):format(label(result.kind), result.status), protected = { doc = 'courts.body', id = id } })
            if changes.status[1] == 'draft' then announce.emit('court.filed', { type = 'court_doc', id = id }, { kind = result.kind, caseNo = result.after.caseNo }) end
        end
        docChanged(id)
        return { id = id, aclSkipped = result.aclSkipped }
    end)

    -- The decision only: status, who, when and why. The paper stays with the department that filed it, which is why
    -- the system writer records it. A formal ruling is still a filing of its own.
    mdt.callback('courts.decide', { perm = 'court.rule' }, function(a, data)
        local id, note = validate.id(data.id), validate.text(data.note or '', 500, true)
        local to = validate.enum(data.decision, { granted = true, denied = true })
        if not id or not note or not to or to == 'denied' and note == '' then return nil, 'bad_request' end
        local doc
        local ok, err = system.update('court_doc', id, {
            { query = [[UPDATE blue_mdt_courts_docs SET status = ?, decided_by = ?, decided_name = ?, decided_at = NOW(), decided_note = NULLIF(?, '')
                WHERE id = ? AND status IN ('filed', 'pending')]], values = { to, a.citizenid, a.name, note, id } },
        }, { reason = 'Courts: filing ' .. to, check = function()
            doc = loadDoc(id)
            if not doc then return false, 'not_found' end
            return mayDecide(a, doc)
        end })
        if not ok then return nil, err end

        mdt.revisions.save(a, 'court_doc', id, nil, { summary = label(to) .. (note ~= '' and ': ' .. note or ''), changes = { status = { doc.status, to } } })
        mdt.audit.log(a, { action = 'court.decide', record = { type = 'court_doc', id = id }, details = { decision = to } })
        local people = readers(partiesOf('court_doc', id))
        people[#people + 1] = doc.filed_by
        for i = #people, 1, -1 do if people[i] == a.citizenid then table.remove(people, i) end end
        notifyAll(people, { kind = 'approval', title = ('%s %s'):format(label(doc.kind), to), protected = { doc = 'courts.body', id = id } })
        docChanged(id)
        return { status = to }
    end)

    mdt.callback('courts.deleteDoc', { perm = 'court.delete' }, function(a, data)
        local id = validate.id(data.id)
        if not id then return nil, 'bad_request' end
        local readers = mdt.readers('court_doc', id)
        local ok, err = mdt.records.delete(a, 'court_doc', id, {
            { query = 'DELETE FROM blue_mdt_courts_docs WHERE id = ?', values = { id } },
            { query = "DELETE FROM blue_mdt_courts_parties WHERE record_type = 'court_doc' AND record_id = ?", values = { id } },
            { query = "DELETE FROM blue_mdt_courts_party_acl WHERE record_type = 'court_doc' AND record_id = ?", values = { id } },
            { query = 'DELETE FROM blue_mdt_courts_discovery WHERE doc_id = ?', values = { id } },
        })
        if not ok then return nil, err end
        mdt.audit.log(a, { action = 'court.delete', record = { type = 'court_doc', id = id } })
        mdt.pushActors(readers, 'courts.changed', { id = id })
        return true
    end)

    shared.loadDoc = loadDoc
end
