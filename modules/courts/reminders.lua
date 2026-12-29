return function(shared)
    local REMIND_MINUTES = shared.REMIND_MINUTES
    local partiesOf = shared.partiesOf
    local mdt = shared.mdt
    local partyIds = shared.partyIds
    local hearingNotice = shared.hearingNotice

    local due <const> = [[status = 'scheduled' AND reminded_at IS NULL
        AND starts_at > NOW() AND starts_at <= DATE_ADD(NOW(), INTERVAL ? MINUTE)]]

    -- The scan only proposes IDs. Every edit and deletion uses this same lock.
    -- A move or restoration clears the marker, starting a new reminder cycle.
    local function remind(id)
        return mdt.records.lock('hearing', id, function()
            local people = partyIds(partiesOf('hearing', id))
            local h = MySQL.single.await([[SELECT UNIX_TIMESTAMP(starts_at) AS startsAt, courtroom
                FROM blue_mdt_courts_hearings WHERE id = ? AND ]] .. due, { id, REMIND_MINUTES })
            if not h then return false end
            local notice = { kind = 'hearing', title = hearingNotice('Court hearing at', h), link = { page = 'hearing', params = { id = id } } }
            local recipients = {}
            for _, cid in ipairs(people) do recipients[cid] = notice end
            local statements = {
                { query = 'UPDATE blue_mdt_courts_hearings SET reminded_at = NOW() WHERE id = ?', values = { id } },
            }
            local deliver = mdt.notify.enqueue(statements, recipients)
            -- Never mark an appointment without durably storing all its notices.
            if not MySQL.transaction.await(statements) then error('reminder transaction failed') end
            deliver()
            return true
        end)
    end

    local function scan()
        local rows = MySQL.query.await('SELECT id FROM blue_mdt_courts_hearings WHERE ' .. due ..
            ' ORDER BY starts_at, id LIMIT 50', { REMIND_MINUTES }) or {}
        for _, h in ipairs(rows) do
            local ok, err = pcall(remind, h.id)
            if not ok then lib.print.error(('hearing reminder %s failed: %s'):format(h.id, err)) end
        end
    end

    CreateThread(function()
        while true do
            Wait(60000)
            if mdt.ready then
                local ok, err = pcall(scan)
                if not ok then lib.print.error(('hearing reminders failed: %s'):format(err)) end
            end
        end
    end)
    return scan
end
