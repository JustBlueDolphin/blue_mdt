return function(shared)
    local validate = shared.validate
    local api = shared.api
    local docs = shared.docs
    local serial = shared.serial
    local config = shared.config
    local collab = shared.collab
    local rooms = shared.rooms
    local transfer = shared.transfer
    local clearTransfer = shared.clearTransfer
    local authorised = shared.authorised
    local editable = shared.editable
    local same = shared.same
    local relay = shared.relay
    local pushPresence = shared.pushPresence
    local leaveLocked = shared.leaveLocked
    local strikes = shared.strikes
    local joinBlocks = shared.joinBlocks
    local snapshotBudget = shared.snapshotBudget
    local STRIKE_WINDOW = shared.STRIKE_WINDOW
    local JOIN_COOLDOWN = shared.JOIN_COOLDOWN
    local memberFor = shared.memberFor

    -- Per-editor token buckets for updates and awareness.
    local buckets = {}

    local function take(src, cost)
        local now = GetGameTimer() / 1000
        local b = buckets[src]

        if not b then
            b = { tokens = config.burst, at = now }
            buckets[src] = b
        end

        b.tokens = math.min(config.burst, b.tokens + (now - b.at) * config.perSecond)
        b.at = now

        if b.tokens < cost then return false end

        b.tokens = b.tokens - cost

        return true
    end

    api.register('docs.update', { custom = true, reason = 'Session token, chunk bounds and current document edit policy.', cost = 0.25, maxBytes = config.updateBytes + 1024 }, function(a, data)
        if type(data.room) ~= 'string' or type(data.chunk) ~= 'string' or #data.chunk > config.updateBytes then return nil, 'too_large' end
        local seq = validate.int(data.seq, 1, 2147483647)
        local part = validate.int(data.part, 1, 64)
        local total = validate.int(data.total, 1, 64)
        if not seq or not part or not total or part > total then return nil, 'bad_request' end
        if type(data.room) ~= 'string' then return nil, 'bad_request' end
        return serial(data.room, function()
            local room, m = memberFor(a, data)
            if not room or not m.ready then return nil, 'restricted' end
            if seq == m.lastAck then return { accepted = true, seq = seq } end
            -- A reader (permission or workflow state, e.g. an approved report): the client keeps the edits as a draft.
            if not editable(room, a.source) then
                clearTransfer(m)
                if room.members[a.source] == m and m.edit then
                    m.edit = false
                    if same(a.source, m) then api.document('blue_mdt:client:docAccess', a.source, room.key, false, { token = m.token }) end
                    pushPresence(room)
                end
                return nil, 'read_only'
            end
            if seq ~= m.lastAck + 1 then clearTransfer(m); return nil, 'bad_sequence' end
            if not take(a.source, 1) then return nil, 'rate_limited' end
            if not m.transfer then m.transfer = { seq = seq, total = total, parts = {}, size = 0 } end
            local t = m.transfer
            t.at = GetGameTimer()
            if t.seq ~= seq or t.total ~= total or t.parts[part] and t.parts[part] ~= data.chunk then clearTransfer(m); return nil, 'bad_sequence' end
            if not t.parts[part] then
                if transfer.bytes + #data.chunk > config.transferBytes then clearTransfer(m); return nil, 'memory_limit' end
                t.parts[part] = data.chunk
                t.size, transfer.bytes = t.size + #data.chunk, transfer.bytes + #data.chunk
            end
            if t.size > math.ceil(config.docBytes / 3) * 4 then clearTransfer(m); return nil, 'too_large' end
            for i = 1, total do if not t.parts[i] then return { received = part } end end
            local update = table.concat(t.parts)
            local result = collab:collabApply(room.key, update, config.docBytes, a.source)
            clearTransfer(m)
            if not result or not result.ok then
                local code = result and result.error
                -- Capacity refusals leave the room untouched and the update valid: the client keeps and retries it.
                if code == 'too_large' or code == 'memory_limit' then return nil, code end
                local now = GetGameTimer()
                local strike = strikes[a.source]
                if not strike or now - strike.at > STRIKE_WINDOW then strike = { count = 0 } end
                strike.count, strike.at = strike.count + 1, now
                strikes[a.source] = strike
                api.document('blue_mdt:client:docReject', a.source, room.key, 'bad_update', { token = m.token })
                if strike.count >= 3 then
                    strikes[a.source] = nil
                    joinBlocks[a.source] = joinBlocks[a.source] or {}
                    joinBlocks[a.source][room.key] = now + JOIN_COOLDOWN
                    leaveLocked(a.source, room.key)
                end
                return nil, 'bad_update'
            end
            m.lastAck = seq
            room.mutation = (room.mutation or 0) + 1
            room.dirty, room.editedSinceRevision = true, true
            room.contributors[m.cid] = m.name
            relay(room, a.source, 'blue_mdt:client:docUpdate', update)
            return { accepted = true, seq = seq }
        end)
    end)

    function docs.awareness(src, key, update)
        if type(key) ~= 'string' or type(update) ~= 'string' or #update > 8192 then return end

        serial(key, function()
        local room = rooms[key]
        local member = room and room.members[src]
        if not member or not member.ready or not authorised(room, src) or not take(src, 0.5) then return end
        local now = GetGameTimer()
        if member.awarenessAt and now - member.awarenessAt < 100 then return end
        member.awarenessAt = now
        member.touched = os.time()

        local stamped = collab:collabAwareness(key, src, update, { name = member.name, color = member.colour, cid = member.cid, edit = member.edit })
        if stamped then relay(room, src, 'blue_mdt:client:docAwareness', stamped) end
        end)
    end

    RegisterNetEvent('blue_mdt:docs:awareness', function(key, update)
        docs.awareness(source, key, update)
    end)

    RegisterNetEvent('blue_mdt:docs:leaveAll', function()
        docs.leaveAll(source)
    end)

    function docs.disconnect(src)
        buckets[src], strikes[src], joinBlocks[src], snapshotBudget[src] = nil, nil, nil, nil
        docs.leaveAll(src)
    end
    AddEventHandler('playerDropped', function() docs.disconnect(source) end)
end
