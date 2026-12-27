return function(shared)
    local audit = shared.audit
    local docs = shared.docs
    local serial = shared.serial
    local collab = shared.collab
    local rooms = shared.rooms
    local memberOf = shared.memberOf
    local clearTransfer = shared.clearTransfer
    local target = shared.target
    local relay = shared.relay
    local pushPresence = shared.pushPresence

    local MENTION_CAP <const> = 20

    -- Called only inside the room queue. Document, references and revision commit together.
    local function persist(room, revision, by)
        if not room.dirty and not (revision and room.editedSinceRevision) then return false end
        local generation = room.mutation or 0
        local snap = collab:collabSnapshot(room.key)
        if not snap then return false end
        local contributors, names = {}, {}
        for cid, name in pairs(room.contributors) do contributors[cid] = name; names[#names + 1] = name end
        table.sort(names)
        local updatedBy = by and by.citizenid or next(contributors)
        local queries = {
            { query = [[INSERT INTO blue_mdt_documents (doc_type, record_id, state, html, text, size, updated_by) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE state = VALUES(state), html = VALUES(html), text = VALUES(text), size = VALUES(size), updated_by = VALUES(updated_by)]],
                values = { room.def.name, room.recordId, snap.state, snap.html, snap.text, snap.size or 0, updatedBy } },
            { query = 'DELETE FROM blue_mdt_mentions WHERE doc_type = ? AND record_id = ?', values = { room.def.name, room.recordId } },
        }
        local old = {}
        for _, row in ipairs(MySQL.query.await('SELECT target_type, target_id FROM blue_mdt_mentions WHERE doc_type = ? AND record_id = ?', { room.def.name, room.recordId }) or {}) do old[row.target_type .. ':' .. row.target_id] = true end
        local mentions = {}
        -- Each person is notified once per open room (deleting and re-adding a mention doesn't notify again),
        -- and at most MENTION_CAP people per save.
        room.notified = room.notified or {}
        local pending = {}
        for _, ref in ipairs(snap.refs or {}) do
            queries[#queries + 1] = { query = 'INSERT IGNORE INTO blue_mdt_mentions (doc_type, record_id, target_type, target_id) VALUES (?, ?, ?, ?)', values = { room.def.name, room.recordId, ref.type, ref.id } }
            if not old[ref.type .. ':' .. ref.id] and (ref.type == 'person' or ref.type == 'officer') and not contributors[ref.id]
                and not room.notified[ref.id] and not pending[ref.id] and #mentions < MENTION_CAP then
                pending[ref.id] = true
                mentions[#mentions + 1] = ref.id
            end
        end
        local writeRevision = revision and room.editedSinceRevision
        if writeRevision then
            queries[#queries + 1] = { query = [[INSERT INTO blue_mdt_revisions (record_type, record_id, revision, author, author_name, summary, snapshot)
            SELECT ?, ?, COALESCE(MAX(revision), 0) + 1, ?, ?, ?, ? FROM blue_mdt_revisions WHERE record_type = ? AND record_id = ?]],
                values = { room.def.name, room.recordId, updatedBy, names[1], ('Edited by ' .. table.concat(names, ', ')):sub(1, 255), json.encode({ html = snap.html }), room.def.name, room.recordId } }
        end
        if not MySQL.transaction.await(queries) then error('document transaction failed') end
        room.savedGeneration = generation
        room.dirty = (room.mutation or 0) ~= generation
        if writeRevision then
            if not room.dirty then room.contributors = {}; room.editedSinceRevision = false end
            room.revisionAt = os.time()
            audit.log(by or (updatedBy and { citizenid = updatedBy, name = contributors[updatedBy] }), { action = 'docs.edit', record = target(room), details = { contributors = names } })
        end
        for _, cid in ipairs(mentions) do
            room.notified[cid] = true -- only once the save committed
            require('server.core.notify').send(cid, { kind = 'mention', title = 'Mentioned in ' .. room.def.label,
                protected = { doc = room.def.name, id = room.recordId } })
        end
        return true
    end

    ---@param src integer
    ---@param key string
    local function leaveLocked(src, key)
        local room = rooms[key]
        local mine = memberOf[src]
        if mine then mine[key] = nil end
        if not room or not room.members[src] then return end

        clearTransfer(room.members[src])
        room.members[src] = nil
        room.count = room.count - 1

        local removal = collab:collabLeave(key, src)
        if removal then relay(room, src, 'blue_mdt:client:docAwareness', removal) end

        if room.count <= 0 then
            persist(room, true)
            collab:collabClose(key)
            rooms[key] = nil
        else
            pushPresence(room)
        end
    end

    local function leave(src, key)
        return serial(key, leaveLocked, src, key)
    end

    ---@param src integer
    function docs.leaveAll(src)
        local mine = memberOf[src]
        if not mine then return end
        local keys = {}
        for key in pairs(mine) do keys[#keys + 1] = key end
        for _, key in ipairs(keys) do
            local ok, err = pcall(leave, src, key)
            if not ok then lib.print.error(('leaving document %s failed: %s'):format(key, err)) end
        end

        memberOf[src] = nil
    end

    shared.persist = persist
    shared.leaveLocked = leaveLocked
    shared.leave = leave
end
