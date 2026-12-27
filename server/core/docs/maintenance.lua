return function(shared)
    local api = shared.api
    local serial = shared.serial
    local config = shared.config
    local collab = shared.collab
    local rooms = shared.rooms
    local TRANSFER_STALE_MS = shared.TRANSFER_STALE_MS
    local clearTransfer = shared.clearTransfer
    local same = shared.same
    local persist = shared.persist
    local leaveLocked = shared.leaveLocked

    CreateThread(function()
        while true do
            Wait(config.saveEvery * 1000)

            local now = os.time()

            local snapshot = {}
            for _, room in pairs(rooms) do snapshot[#snapshot + 1] = room end
            for _, room in ipairs(snapshot) do
                local ok, err = pcall(serial, room.key, function()
                    if rooms[room.key] ~= room then return end
                    local nowMs = GetGameTimer()
                    for _, m in pairs(room.members) do
                        if m.transfer and nowMs - (m.transfer.at or 0) > TRANSFER_STALE_MS then clearTransfer(m) end
                    end
                    local expired = {}
                    for src, m in pairs(room.members) do if now - m.touched > config.idleSeconds then expired[#expired + 1] = src end end
                    for _, src in ipairs(expired) do
                        local m = room.members[src] -- an earlier leave can await: re-read and re-check each one
                        if m then
                            if same(src, m) then api.document('blue_mdt:client:docClosed', src, room.key, 'idle', { token = m.token }) end
                            leaveLocked(src, room.key)
                        end
                    end
                    if rooms[room.key] == room then
                        persist(room, room.editedSinceRevision and now - room.revisionAt >= config.revisionEvery)
                        if room.count == 0 then collab:collabClose(room.key); rooms[room.key] = nil end
                    end
                end)
                if not ok then lib.print.error(('saving document %s failed: %s'):format(room.key, err)) end
            end
        end
    end)

    AddEventHandler('onResourceStop', function(resource)
        if resource ~= GetCurrentResourceName() then return end

        -- Stop handlers cannot await database work reliably. The one-second saver checkpoints live edits.
    end)
end
