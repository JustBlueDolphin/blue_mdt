return function(shared)
    local validate = shared.validate
    local access = shared.access
    local api = shared.api
    local docs = shared.docs
    local serial = shared.serial
    local policy = shared.policy
    local config = shared.config
    local collab = shared.collab
    local COLOURS = shared.COLOURS
    local rooms = shared.rooms
    local memberOf = shared.memberOf
    local clearTransfer = shared.clearTransfer
    local target = shared.target
    local presence = shared.presence
    local authorised = shared.authorised
    local editable = shared.editable
    local pushPresence = shared.pushPresence
    local definitions = shared.definitions
    local persist = shared.persist
    local leave = shared.leave

    local token = 0
    ---@param data table
    ---@return MdtDocType? def
    ---@return string? recordId
    local function parseRef(data)
        local def = definitions()[data.doc]
        local id = validate.id(data.id)

        if def and id then return def, id end
    end

    -- Abuse budgets that outlive a member token: refused merges per source (decaying), a join cooldown per
    -- source and room after three refusals, and a per-source byte budget for full-state snapshots.
    local strikes, joinBlocks, snapshotBudget = {}, {}, {}
    local STRIKE_WINDOW <const>, JOIN_COOLDOWN <const> = 60000, 30000

    local function joinedReply(room, member)
        return { room = room.key, token = member.token, policyGeneration = policy.generation, canEdit = member.edit, me = { name = member.name, colour = member.colour, cid = member.cid }, members = presence(room) }
    end

    -- Join reserves membership; ready delivers state after the NUI receiver exists; ack enables relays.
    -- Joining again with the same client ID is idempotent: same token, no new snapshot.
    api.register('docs.join', { custom = true, reason = 'Record and document view policy checked before and after SQL.' }, function(a, data)
        local def, id = parseRef(data)
        if not def then return nil, 'bad_request' end
        local key = def.name .. ':' .. id
        return serial(key, function()
            local blocked = joinBlocks[a.source] and joinBlocks[a.source][key]
            if blocked and GetGameTimer() < blocked then return nil, 'rate_limited' end
            -- A stale envelope read is uncertainty, not a refusal: the client retries it with backoff.
            local readable, why = docs.canRead(a, def, id)
            if not readable then return nil, why == 'stale' and 'stale' or 'restricted' end
            local mine, total = 0, 0
            for _ in pairs(memberOf[a.source] or {}) do mine = mine + 1 end
            for _ in pairs(rooms) do total = total + 1 end
            if not (memberOf[a.source] or {})[key] and mine >= config.maxRoomsPerPlayer then return nil, 'room_limit' end
            local room = rooms[key]
            if not room then
                local state = MySQL.scalar.await('SELECT state FROM blue_mdt_documents WHERE doc_type = ? AND record_id = ?', { def.name, id })
                readable, why = docs.canRead(a, def, id)
                if not readable then return nil, why == 'stale' and 'stale' or 'restricted' end
                total = 0
                for _ in pairs(rooms) do total = total + 1 end
                if total >= config.maxRooms then return nil, 'room_limit' end
                local opened = collab:collabOpen(key, state, config.docBytes)
                if not opened or not opened.ok then return nil, opened and opened.error or 'document_error' end
                room = { key = key, def = def, recordId = id, members = {}, count = 0, dirty = false, contributors = {}, revisionAt = os.time(), editedSinceRevision = false, mutation = 0 }
                rooms[key] = room
            end
            mine = 0
            for _ in pairs(memberOf[a.source] or {}) do mine = mine + 1 end
            if not room.members[a.source] and mine >= config.maxRoomsPerPlayer then return nil, 'room_limit' end
            if not room.members[a.source] and room.count >= config.maxEditors then return nil, 'room_full' end
            local clientId = validate.int(data.clientID, 0, 4294967295)
            local existing = room.members[a.source]
            if existing and existing.clientId == clientId and existing.cid == a.citizenid then
                existing.touched = os.time()
                return joinedReply(room, existing)
            end
            if not clientId or not collab:collabJoin(key, a.source, clientId) then return nil, 'bad_client' end
            if not room.members[a.source] and room.count >= config.maxEditors then return nil, 'room_full' end
            if not room.members[a.source] then room.count = room.count + 1 end
            clearTransfer(room.members[a.source])
            token = token + 1
            local member = { cid = a.citizenid, name = a.name, colour = COLOURS[room.count % #COLOURS + 1], edit = false, generation = a.generation,
                token = tostring(token), lastAck = 0, touched = os.time(), clientId = clientId }
            room.members[a.source] = member
            memberOf[a.source] = memberOf[a.source] or {}
            memberOf[a.source][key] = true
            member.edit = editable(room, a.source)
            if room.members[a.source] ~= member then return nil, 'restricted' end
            return joinedReply(room, member)
        end)
    end)

    local function memberFor(a, data)
        local room = type(data.room) == 'string' and rooms[data.room]
        local m = room and room.members[a.source]
        if not m or m.token ~= data.token or not authorised(room, a.source) then return nil end
        m.touched = os.time()
        return room, m
    end

    api.register('docs.ready', { custom = true, reason = 'Validates joined session and current view policy.' }, function(a, data)
        if type(data.room) ~= 'string' then return nil, 'bad_request' end
        return serial(data.room, function()
            local room, m = memberFor(a, data)
            if not room then return nil, 'restricted' end
            if m.delivering then return true end
            -- Refill at the latent drain rate; refuse before encoding when the last known size would overdraw.
            local now = GetGameTimer()
            local budget = snapshotBudget[a.source] or { bytes = config.snapshotBurst, at = now }
            snapshotBudget[a.source] = budget
            budget.bytes = math.min(config.snapshotBurst, budget.bytes + (now - budget.at) / 1000 * config.snapshotPerSecond)
            budget.at = now
            if budget.bytes < math.min(room.stateBytes or 0, config.snapshotBurst) then return nil, 'rate_limited' end
            local state = collab:collabState(room.key)
            room.stateBytes = state and #state or 0
            budget.bytes = budget.bytes - room.stateBytes
            m.delivering = true
            TriggerLatentClientEvent('blue_mdt:client:docState', a.source, 200000, room.key, { token = m.token, state = state, policy = policy.generation })
            return true
        end)
    end)
    api.register('docs.ack', { custom = true, reason = 'Validates joined session and current view policy.' }, function(a, data)
        if type(data.room) ~= 'string' then return nil, 'bad_request' end
        return serial(data.room, function()
            local room, m = memberFor(a, data)
            if not room then return nil, 'restricted' end
            m.ready = true
            pushPresence(room)
            return { awareness = collab:collabAwarenessAll(room.key) }
        end)
    end)

    api.register('docs.leave', { offDuty = true, custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
        if type(data.room) == 'string' then
            local room = rooms[data.room]
            local m = room and room.members[a.source]
            if m and m.token == data.token then leave(a.source, data.room) end
        end
        return true
    end)

    api.register('docs.snapshot', { custom = true, reason = 'Handler authorises the requested record or caller-owned session data.' }, function(a, data)
        local room = type(data.room) == 'string' and rooms[data.room]
        if not room or not room.members[a.source] or room.members[a.source].token ~= data.token then return nil, 'not_found' end
        if not room.members[a.source].edit then return nil, 'no_permission' end

        local allowed, reason = access.can(a, room.def.edit, target(room))
        if not allowed and reason ~= 'stale' then return nil, 'restricted' end
        local ok, problem = serial(room.key, function()
            if not authorised(room, a.source) or not editable(room, a.source) then return false end
            -- A clean room needs no write. A missing snapshot of dirty text must be retried.
            if not persist(room, true, a) and (room.dirty or room.editedSinceRevision) then
                return false, 'snapshot_unavailable'
            end
            return true
        end)
        if not ok then return nil, problem or 'restricted' end

        return { savedAt = os.time() }
    end)

    shared.parseRef = parseRef
    shared.strikes = strikes
    shared.joinBlocks = joinBlocks
    shared.snapshotBudget = snapshotBudget
    shared.STRIKE_WINDOW = STRIKE_WINDOW
    shared.JOIN_COOLDOWN = JOIN_COOLDOWN
    shared.memberFor = memberFor
end
