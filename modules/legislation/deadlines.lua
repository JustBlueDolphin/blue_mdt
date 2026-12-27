return function(shared)
    local decide = shared.decide

    -- Votes past their deadline are closed here, as the system (no player decides them).
    local function closeOverdue()
        for _, row in ipairs(MySQL.query.await("SELECT id FROM blue_mdt_legislation_bills WHERE status = 'vote' AND vote_deadline <= NOW() LIMIT 20") or {}) do
            local ok, err = pcall(decide, nil, row.id)
            if not ok then lib.print.error(('closing the vote on bill %s failed: %s'):format(row.id, err)) end
        end
    end

    CreateThread(function()
        while true do
            Wait(30000)
            local ok, err = pcall(closeOverdue) -- a database error must not end the loop
            if not ok then lib.print.error(('closing overdue votes failed: %s'):format(err)) end
        end
    end)

    shared.closeOverdue = closeOverdue
end
