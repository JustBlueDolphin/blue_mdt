return function(shared)
    local access = shared.access
    local records = shared.records
    local api = shared.api
    local docs = shared.docs
    local collab = shared.collab
    local rooms = shared.rooms
    local definitions = shared.definitions
    local parseRef = shared.parseRef

    ---The stored render of a document for read-only viewing. Live when the room is open.
    api.register('docs.render', { read = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
        local def, id = parseRef(data)
        if not def then return nil, 'bad_request' end
        if not docs.canRead(a, def, id) then return nil, 'restricted' end

        local room = rooms[def.name .. ':' .. id]

        if room then
            local snap = collab:collabSnapshot(room.key)
            return { html = snap and snap.html or '', savedAt = os.time(), live = true }
        end

        local row = MySQL.single.await('SELECT html, UNIX_TIMESTAMP(updated_at) AS savedAt FROM blue_mdt_documents WHERE doc_type = ? AND record_id = ?', { def.name, id })

        if not docs.canRead(a, def, id) then return nil, 'restricted' end
        return { html = row and row.html or '', savedAt = row and row.savedAt or nil }
    end)

    ---Removes every reference chip whose record is not public.
    ---@param html string
    ---@return string
    function docs.publicHtml(html)
        local chips = {}

        for t, id in html:gmatch('<span data%-ref%-type="([%w_]+)" data%-ref%-id="([^"]+)"></span>') do
            chips[t] = chips[t] or {}
            table.insert(chips[t], id)
        end

        local public = {}
        for t, ids in pairs(chips) do public[t] = records.type(t) and access.publicIds(t, ids) or {} end

        return (html:gsub('<span data%-ref%-type="([%w_]+)" data%-ref%-id="([^"]+)"></span>', function(t, id)
            if public[t] and public[t][id] then return nil end
            return ''
        end))
    end

    ---A public document for the civilian portal: only when the type allows it and the record is public.
    api.register('docs.public', { read = true, public = true, reason = 'Public endpoint; handler restricts data to public records.' }, function(_, data)
        local def, id = parseRef(data)
        if not def or not def.public then return nil, 'not_found' end
        if not access.isPublic(def.record, id) then return nil, 'not_found' end

        local html = MySQL.scalar.await('SELECT html FROM blue_mdt_documents WHERE doc_type = ? AND record_id = ?', { def.name, id })

        if not access.isPublic(def.record, id) then return nil, 'not_found' end
        return { html = docs.publicHtml(html or '') }
    end)

    ---The stored sanitised HTML of a document (check access first).
    ---@param subject integer|MdtActor
    ---@param docType string
    ---@param recordId string
    ---@return string?
    function docs.html(subject, docType, recordId)
        local def = definitions()[docType]
        if not def or not docs.canRead(subject, def, recordId) then return nil end
        local html = MySQL.scalar.await('SELECT html FROM blue_mdt_documents WHERE doc_type = ? AND record_id = ?', { docType, recordId })
        if not docs.canRead(subject, def, recordId) then return nil end
        return html
    end
end
