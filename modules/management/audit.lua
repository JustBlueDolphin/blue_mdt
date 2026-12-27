return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local SILENT = shared.SILENT
    local keys = shared.keys

    -- ── Audit log ────────────────────────────────────────────────────────────────────────────────────────
    -- Filters and counts run only over entries the reader may see: an entry about a record they cannot view is
    -- left out entirely, so no filter (actor, action, record, date) can confirm that such a record or entry
    -- exists. Record visibility is decided per entry by mdt.can, so matching entries are scanned newest first in
    -- bounded chunks; past AUDIT_SCAN raw rows the page says `capped` and asks for narrower filters. A record id
    -- filter is answered only for a record the reader may view: a hidden id and a missing one both stop after the
    -- same envelope checks, so neither the reply nor the work done tells them apart.

    local AUDIT_SCAN <const> = 2000
    local AUDIT_CHUNK <const> = 250

    local function auditVisible(a, row)
        if a.superadmin or not row.recordType or not row.recordId then return true end
        local def = mdt.records.type(row.recordType)
        return def ~= nil and mdt.can(a, def.permission .. '.view', { type = row.recordType, id = row.recordId }, SILENT) == true
    end

    local function preload(rows)
        local byType = {}
        for _, row in ipairs(rows) do
            if row.recordType and row.recordId and mdt.records.type(row.recordType) then
                byType[row.recordType] = byType[row.recordType] or {}
                table.insert(byType[row.recordType], row.recordId)
            end
        end
        for recordTypeName, ids in pairs(byType) do mdt.records.envelopes(recordTypeName, ids) end
    end

    ---Whether the reader may view the record `recordId` of `recordType`, or of any type when that is ''.
    local function recordVisible(a, recordType, recordId)
        local names = { recordType }
        if recordType == '' then names = keys(mdt.records.types()) end
        for _, typeName in ipairs(names) do
            local row = { recordType = typeName, recordId = recordId }
            preload({ row })
            if auditVisible(a, row) then return true end
        end
        return false
    end

    mdt.callback('management.audit', { read = true, perm = 'audit.view' }, function(a, data)
        local page = validate.page(data, 50)
        local actorId = data.actor ~= nil and data.actor ~= '' and validate.citizenid(data.actor) or ''
        local action = data.action ~= nil and validate.text(data.action, 64, true) or ''
        local recordType = data.recordType ~= nil and validate.text(data.recordType, 48, true) or ''
        local recordId = data.recordId ~= nil and data.recordId ~= '' and validate.id(data.recordId) or ''
        local from = validate.int(data.from, 0, 4102444800) or 0
        local to = validate.int(data.to, 0, 4102444800) or 0
        if not actorId or not action or not recordType or not recordId then return nil, 'bad_request' end
        if recordType ~= '' and not recordType:match('^[%w_%.]+$') then return nil, 'bad_request' end
        -- An id alone could match a readable record of one type and a hidden one of another (review 4, R4-2).
        if recordId ~= '' and recordType == '' and not a.superadmin then return nil, 'type_required' end

        local prefix = ''
        if action:sub(-1) == '.' then
            prefix = action:gsub('[%%_\\]', '\\%0') .. '%'
            action = ''
        end

        -- Members' rows only: the actor's department at the time is stored with each entry.
        local departments = a.superadmin and { 0 } or mdt.granting(a, 'audit.view')
        if #departments == 0 then return validate.pageResult({}, 0, page) end
        if recordId ~= '' and not a.superadmin and not recordVisible(a, recordType, recordId) then
            local empty = validate.pageResult({}, 0, page)
            empty.capped = false
            return empty
        end

        local filter = {
            actorId, actorId, action, action, prefix, prefix, recordType, recordType, recordId, recordId,
            from, from, to, to, a.superadmin and 1 or 0, departments,
        }
        local where = [[WHERE (? = '' OR citizenid = ?) AND (? = '' OR action = ?) AND (? = '' OR action LIKE ?)
        AND (? = '' OR record_type = ?) AND (? = '' OR record_id = ?)
        AND (? = 0 OR created_at >= FROM_UNIXTIME(?)) AND (? = 0 OR created_at <= FROM_UNIXTIME(?))
        AND (? = 1 OR department_id IN (?)) AND (? = 0 OR id < ?)]]

        local total, ids, scanned, cursor, capped = 0, {}, 0, 0, false
        while true do
            local params = { table.unpack(filter) }
            params[#params + 1], params[#params + 2], params[#params + 3] = cursor, cursor, AUDIT_CHUNK
            local chunk = MySQL.query.await('SELECT id, record_type AS recordType, record_id AS recordId FROM blue_mdt_audit '
                .. where .. ' ORDER BY id DESC LIMIT ?', params) or {}
            preload(chunk)
            for _, row in ipairs(chunk) do
                if auditVisible(a, row) then
                    total = total + 1
                    if total > page.offset and #ids < page.perPage then ids[#ids + 1] = row.id end
                end
            end
            scanned = scanned + #chunk
            if #chunk < AUDIT_CHUNK then break end
            if scanned >= AUDIT_SCAN then capped = true; break end
            cursor = chunk[#chunk].id
        end

        local rows = #ids > 0 and MySQL.query.await([[SELECT id, UNIX_TIMESTAMP(created_at) AS at, citizenid, name, department_id AS department,
        action, permission, result, record_type AS recordType, record_id AS recordId, details
        FROM blue_mdt_audit WHERE id IN (?) ORDER BY id DESC]], { ids }) or {}

        -- The page query awaited: check every entry again before returning it.
        preload(rows)
        local out = {}
        for _, row in ipairs(rows) do
            if auditVisible(a, row) then
                row.details = validate.json(row.details, row.details)
                if row.result ~= nil then row.result = row.result == 1 or row.result == true end
                out[#out + 1] = row
            end
        end

        local result = validate.pageResult(out, total, page)
        result.capped = capped
        return result
    end)
end
