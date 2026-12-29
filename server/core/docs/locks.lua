return function(shared)
    local actor = shared.actor
    local records = shared.records
    local api = shared.api
    local docs = shared.docs
    local serial = shared.serial
    local policy = shared.policy
    local collab = shared.collab
    local rooms = shared.rooms
    local memberOf = shared.memberOf
    local clearTransfer = shared.clearTransfer
    local authorised = shared.authorised
    local editable = shared.editable
    local same = shared.same
    local pushPresence = shared.pushPresence
    local definitions = shared.definitions
    local persist = shared.persist
    local leaveLocked = shared.leaveLocked

    function docs.withRecord(recordType, id, fn)
        local keys = {}
        for name, def in pairs(definitions()) do if def.record == recordType then keys[#keys + 1] = name .. ':' .. id end end
        table.sort(keys)
        local function lock(i)
            if i <= #keys then return serial(keys[i], function() return lock(i + 1) end) end
            local result = fn()
            if result then
                for _, key in ipairs(keys) do
                    local room = rooms[key]
                    if room then
                        for src, m in pairs(room.members) do
                            clearTransfer(m)
                            if same(src, m) then TriggerClientEvent('blue_mdt:client:docClosed', src, key, 'not_found', { token = m.token, policy = policy.generation }) end
                            if memberOf[src] then memberOf[src][key] = nil end
                        end
                        collab:collabClose(key)
                        rooms[key] = nil
                    end
                end
            end
            return result
        end
        return lock(1)
    end

    -- Inside the room queue: closes members who may no longer read it and tells the others when their edit
    -- right changed (read-only editors keep their unsent edits as a draft, see session.svelte.js).
    local function recheckMembers(room, members)
        for _, entry in ipairs(members) do
            local src, m = entry[1], entry[2]
            if room.members[src] == m then
                local a = actor.get(src)
                if not a or not authorised(room, src) then
                    if same(src, m) then TriggerClientEvent('blue_mdt:client:docClosed', src, room.key, 'restricted', { token = m.token }) end
                    leaveLocked(src, room.key)
                else
                    local edit = editable(room, src)
                    if room.members[src] == m and edit ~= m.edit then
                        m.edit = edit
                        if same(src, m) then TriggerClientEvent('blue_mdt:client:docAccess', src, room.key, edit, { token = m.token }) end
                        pushPresence(room)
                    end
                end
            end
        end
    end

    local function membersOf(room, onlySource)
        local members = {}
        for src, m in pairs(room.members) do if not onlySource or src == onlySource then members[#members + 1] = { src, m } end end
        return members
    end

    ---Runs `fn` holding the record's lock (records.lock) and every document room of that record, after saving
    ---what those rooms accepted so far. Document updates arriving meanwhile wait, and are checked against the
    ---new state afterwards; before the lock is released every editor is rechecked, so the ones whose canEdit
    ---turned false are read-only. Use it for status changes that end editing (approving a report).
    ---`fn` may call records.update/setAccess/tags.set on this record; it must not lock another record.
    ---@param name string a document type, or the record type
    ---@param id string|integer
    ---@param fn function
    function docs.lock(name, id, fn)
        assert(type(fn) == 'function', 'docs.lock needs a function')
        local recordType = definitions()[name] and definitions()[name].record or name
        assert(records.type(recordType), 'docs.lock: unknown document or record type ' .. tostring(name))
        id = tostring(id)
        local keys = {}
        for docName, def in pairs(definitions()) do if def.record == recordType then keys[#keys + 1] = docName .. ':' .. id end end
        table.sort(keys)
        local function hold(i)
            if i <= #keys then return serial(keys[i], hold, i + 1) end
            for _, key in ipairs(keys) do if rooms[key] then persist(rooms[key]) end end
            local result = table.pack(pcall(fn))
            for _, key in ipairs(keys) do
                local room = rooms[key]
                if room then
                    local ok, err = pcall(recheckMembers, room, membersOf(room))
                    if not ok then lib.print.error(('rechecking document %s failed: %s'):format(key, err)) end
                end
            end
            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end
        return records.lock(recordType, id, hold, 1)
    end

    ---Re-checks everyone in every room (after roles, duty or a record's access changed).
    function docs.recheck(scope, onlySource)
        local snapshot = {}
        for key, room in pairs(rooms) do
            if not scope or (room.def.record == scope.type and room.recordId == tostring(scope.id)) then
            snapshot[#snapshot + 1] = { key, room, membersOf(room, onlySource) }
            end
        end
        for _, item in ipairs(snapshot) do
            local ok, err = pcall(serial, item[1], function()
                local room = item[2]
                if rooms[item[1]] ~= room then return end
                recheckMembers(room, item[3])
            end)
            if not ok then lib.print.error(('rechecking document %s failed: %s'):format(item[1], err)) end
        end
    end

    actor.onInvalidate(function(src)
        if src then api.push(src, 'policy.changed', { refresh = true }) else api.broadcast('policy.changed', { refresh = true }) end
        SetTimeout(0, function() docs.recheck(nil, src) end)
    end)
    policy.onChange(function(scope)
        -- Record changes invalidate local reference caches; only personal invalidation refreshes a session.
        -- Limit notifications to current viewers of this record. Global sharing/tag changes reach open MDTs.
        if scope then
            local recipients = api.recordViewers(scope.type, scope.id)
            for _, room in pairs(rooms) do
                if room.def.record == scope.type and room.recordId == scope.id then
                    for src, m in pairs(room.members) do if same(src, m) then recipients[src] = true end end
                end
            end
            for src, how in pairs(recipients) do
                api.push(src, 'policy.changed', how == 'overflow' and { generation = policy.generation } or { generation = policy.generation, record = scope })
            end
        else api.broadcast('policy.changed', { generation = policy.generation }) end
        SetTimeout(0, function() docs.recheck(scope) end)
    end)
    AddEventHandler('blue_mdt:logout', function(src) docs.leaveAll(src) end)
end
