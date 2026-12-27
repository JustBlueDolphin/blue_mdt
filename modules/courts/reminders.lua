return function(shared)
    local REMIND_MINUTES = shared.REMIND_MINUTES
    local partiesOf = shared.partiesOf
    local notifyAll = shared.notifyAll
    local partyIds = shared.partyIds
    local hearingNotice = shared.hearingNotice

    -- Reminders: every party of a scheduled hearing gets one notice shortly before it starts.
    CreateThread(function()
        while true do
            Wait(60000)
            -- A database error must not end the loop: log it and try again next minute.
            local okLoop, loopErr = pcall(function()
                local rows = MySQL.query.await([[SELECT id, UNIX_TIMESTAMP(starts_at) AS startsAt, courtroom FROM blue_mdt_courts_hearings
                WHERE status = 'scheduled' AND reminded_at IS NULL AND starts_at > NOW() AND starts_at <= DATE_ADD(NOW(), INTERVAL ? MINUTE) LIMIT 50]], { REMIND_MINUTES }) or {}
                for _, h in ipairs(rows) do
                    if MySQL.update.await('UPDATE blue_mdt_courts_hearings SET reminded_at = NOW() WHERE id = ? AND reminded_at IS NULL', { h.id }) == 1 then
                        local ok, err = pcall(notifyAll, partyIds(partiesOf('hearing', h.id)), { kind = 'reminder', title = hearingNotice('Court hearing at', h), link = { page = 'hearing', params = { id = h.id } } })
                        if not ok then lib.print.error(('hearing reminder %s failed: %s'):format(h.id, err)) end
                    end
                end
            end)
            if not okLoop then lib.print.error(('hearing reminders failed: %s'):format(loopErr)) end
        end
    end)
end
