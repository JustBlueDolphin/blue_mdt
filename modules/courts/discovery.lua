return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local SILENT = shared.SILENT
    local readers = shared.readers
    local partiesOf = shared.partiesOf
    local addReaders = shared.addReaders
    local isParty = shared.isParty
    local notifyAll = shared.notifyAll
    local docChanged = shared.docChanged
    local loadDoc = shared.loadDoc

    -- Discovery: a request for records linked to the document. Who may ask: the owning department (court.request
    -- on the document), or a reader-role party of the document holding court.request (the defense attorney on
    -- the case); being able to read the document is not enough. Who decides: court.discovery on the document,
    -- which reaches only its owning department. Approving shares, read only, each record the approver may see
    -- and share at that moment (`.view`, `.access`, and `.seal` when sealed), with the requester as a named reader.
    ---@return boolean? allowed, boolean? asParty
    local function mayRequest(a, docId)
        if mdt.can(a, 'court.request', { type = 'court_doc', id = docId }, SILENT) then return true, false end
        if (mdt.can(a, 'court.request', nil, SILENT)) and isParty('court_doc', docId, a.citizenid) then return true, true end
        return false
    end

    mdt.callback('courts.requestDiscovery', { perm = 'court.request' }, function(a, data)
        local id = validate.id(data.docId)
        local request = validate.text(data.request, 1000)
        if not id or not request then return nil, 'bad_request' end
        local target = { type = 'court_doc', id = id }
        if not mdt.can(a, 'court.view', target) then return nil, 'restricted' end

        -- Under the document's lock: party changes and decisions on this document wait for it.
        local doc
        local ok, err = mdt.records.lock('court_doc', id, function()
            doc = loadDoc(id)
            if not doc then return nil, 'not_found' end
            if not mayRequest(a, id) then return nil, 'not_party' end

            local allowed = {}
            for _, l in ipairs(validate.json(doc.links, {})) do allowed[l.type .. ':' .. l.id] = l end
            local keys = validate.list(data.items, 20, function(item)
                local key = type(item) == 'table' and type(item.type) == 'string' and (item.type .. ':' .. tostring(item.id))
                return key and allowed[key] and key or nil
            end)
            local items = {}
            for i, key in ipairs(keys) do items[i] = allowed[key] end

            local pending = MySQL.scalar.await("SELECT COUNT(*) FROM blue_mdt_courts_discovery WHERE doc_id = ? AND requested_by = ? AND status = 'pending'", { id, a.citizenid }) or 0
            if pending >= 5 then return nil, 'too_many_requests' end
            -- The reads above awaited.
            if not mdt.can(a, 'court.view', target, SILENT) then return nil, 'restricted' end
            local allowedNow, asParty = mayRequest(a, id)
            if not allowedNow then return nil, 'not_party' end

            MySQL.insert.await('INSERT INTO blue_mdt_courts_discovery (doc_id, requested_by, requested_name, request, items, as_party) VALUES (?, ?, ?, ?, ?, ?)',
                { id, a.citizenid, a.name, request, json.encode(items), asParty and 1 or 0 })
            mdt.audit.log(a, { action = 'court.request', record = target, details = { items = #items } })
            mdt.revisions.save(a, 'court_doc', id, nil, { summary = 'Discovery requested', changes = { discovery = { nil, #items } } })
            return true
        end)
        if not ok then return nil, err end

        local notify = readers(partiesOf('court_doc', id))
        if doc.filed_by then notify[#notify + 1] = doc.filed_by end
        for i = #notify, 1, -1 do if notify[i] == a.citizenid then table.remove(notify, i) end end
        notifyAll(notify, { kind = 'approval', title = 'Discovery requested', protected = { doc = 'courts.body', id = id } })
        docChanged(id)
        return true
    end)

    ---Shares one requested record with the requester, holding that record's lock, with the approver's live rights.
    ---A request made as a party is shared only while the requester is still a reader-role party of the document.
    local function shareItem(a, docId, requester, asParty, item)
        local def = type(item) == 'table' and mdt.records.type(item.type)
        local itemId = def and validate.id(item.id)
        if not itemId then return 'not_found' end
        local ok, err = mdt.records.lock(def.name, itemId, function()
            local subject = { type = def.name, id = itemId }
            local seen, why = mdt.can(a, def.permission .. '.view', subject)
            if not seen then return nil, why == 'not_found' and 'not_found' or 'restricted' end
            if not mdt.can(a, 'court.discovery', { type = 'court_doc', id = docId }, SILENT) then return nil, 'no_permission' end
            if asParty and not isParty('court_doc', docId, requester) then return nil, 'not_party' end
            return addReaders(a, def.name, itemId, { requester })
        end)
        return ok and 'shared' or (err or 'failed')
    end

    mdt.callback('courts.decideDiscovery', { perm = 'court.discovery' }, function(a, data)
        local requestId = validate.int(data.id, 1)
        local note = validate.text(data.note or '', 255, true)
        if not requestId or not note then return nil, 'bad_request' end
        local approve = validate.bool(data.approve)
        local row = MySQL.single.await('SELECT id, doc_id, requested_by, items, status, as_party FROM blue_mdt_courts_discovery WHERE id = ?', { requestId })
        if not row then return nil, 'not_found' end
        local target = { type = 'court_doc', id = row.doc_id }
        if not mdt.can(a, 'court.view', target) then return nil, 'restricted' end
        if not mdt.can(a, 'court.discovery', target) then return nil, 'no_permission' end

        -- The claim is a checked update of the document naming `discovery`: the owning department only,
        -- re-checked at commit, with the request still pending and not the approver's own.
        local status = approve and 'approved' or 'denied'
        local claimed, err = mdt.records.update(a, 'court_doc', row.doc_id, {
            { query = "UPDATE blue_mdt_courts_discovery SET status = ?, decided_by = ?, decided_name = ?, decided_at = NOW(), note = ? WHERE id = ? AND status = 'pending'",
                values = { status, a.citizenid, a.name, note ~= '' and note or nil, requestId } },
        }, { action = 'discovery', check = function(actor)
            local current = MySQL.single.await('SELECT id, doc_id, requested_by, items, status FROM blue_mdt_courts_discovery WHERE id = ?', { requestId })
            if not current or current.status ~= 'pending' then return false, 'bad_status' end
            if current.requested_by == actor.citizenid then return false, 'own_request' end
            return true
        end })
        if not claimed then return nil, err end

        local results = {}
        if approve then
            for _, item in ipairs(validate.json(row.items, {})) do
                results[#results + 1] = { type = type(item) == 'table' and item.type or nil, id = type(item) == 'table' and item.id or nil, result = shareItem(a, row.doc_id, row.requested_by, row.as_party == 1 or row.as_party == true, item) }
            end
            MySQL.update.await('UPDATE blue_mdt_courts_discovery SET result = ? WHERE id = ?', { json.encode(results), requestId })
        end

        mdt.audit.log(a, { action = 'court.discovery', record = target, details = { request = requestId, status = status, results = results } })
        mdt.revisions.save(a, 'court_doc', row.doc_id, nil, { summary = ('Discovery %s'):format(status), changes = { discovery = { 'pending', status } } })
        mdt.notify.send(row.requested_by, { kind = 'approval', title = ('Discovery %s'):format(status), protected = { doc = 'courts.body', id = row.doc_id } })
        docChanged(row.doc_id)
        return { status = status, results = results }
    end)
end
