return function(shared)
    local mdt = shared.mdt
    local admin = shared.admin
    local SILENT = shared.SILENT
    local SCOPE = shared.SCOPE

    -- ── Serialising writes and publishing policy ─────────────────────────────────────────────────────────
    -- One management write at a time, across every department: an explicit deny in one department reaches its
    -- members' other memberships (and so the other department's last administrator), so the invariant is not
    -- local to a department. The foundation's record lock gives the FIFO and releases on failure.
    -- A write commits, then reloads the directory before it replies, so no revoked permission keeps working
    -- after the reply. When a reload fails the change is committed but not live: every later write reloads
    -- first and refuses with reload_failed until that works.

    ---@type table<string, fun()> reloads owed after a committed change
    local owed = {}

    local RELOADS <const> = {
        departments = function() admin.departments.reload() end,
        seed = function()
            -- Registered permission defaults reach a new department now, not at the next restart.
            if admin.permissions.seedDefaults(admin.departments) then admin.departments.reload() end
        end,
        sharing = function() admin.sharing.reload() end,
        tags = function() admin.tags.reload() end,
    }
    local ORDER <const> = { 'departments', 'seed', 'sharing', 'tags' }

    local scheduleRetry

    ---Runs the reloads owed plus `wanted`; true when all of them worked.
    ---@param wanted string[]?
    ---@return boolean
    local function publish(wanted)
        for _, kind in ipairs(wanted or {}) do owed[kind] = true end
        for _, kind in ipairs(ORDER) do
            if owed[kind] then
                local ok, err = pcall(RELOADS[kind])
                if not ok then
                    lib.print.error(('management %s reload failed: %s'):format(kind, err))
                    scheduleRetry()
                    return false
                end
                owed[kind] = nil
            end
        end
        admin.departments.published()
        return true
    end

    local retryScheduled = false
    scheduleRetry = function()
        if retryScheduled then return end
        retryScheduled = true
        SetTimeout(15000, function()
            -- Same lock order as writes: record lock, then policy gate.
            mdt.records.lock(SCOPE, 'all', function()
                if next(owed) then
                    lib.print.error('management retrying unpublished policy')
                    admin.departments.change(function() return publish() end)
                end
            end)
            retryScheduled = false
            if next(owed) then scheduleRetry() end
        end)
    end

    local function locked(fn)
        return mdt.records.lock(SCOPE, 'all', function()
            if next(owed) then
                local ok = admin.departments.change(function() return publish() end)
                if not ok then return nil, 'reload_failed' end
            end
            return fn()
        end)
    end

    local function managers(viewer) return mdt.can(viewer, 'management.view', nil, SILENT) end

    ---The reply of a committed write. The directory reload rebuilt every actor, so the wrapper answers the caller
    ---with session_changed: the page learns that this very request committed from a push carrying its token.
    ---@param a MdtActor
    ---@param data table
    ---@param result any
    ---@param pushed table
    local function committed(a, data, result, pushed)
        local token = type(data.commit) == 'string' and #data.commit <= 40 and data.commit:match('^[%w%-]+$')
        -- The reload rebuilt the caller's actor, so match the character, not the generation (mgmt-5 R5-2).
        if token and mdt.sameCharacter(a) then mdt.push(a.source, 'management.committed', { commit = token, result = result }) end
        mdt.broadcast('management.changed', pushed or {}, managers)
        return result
    end

    ---Every management write runs in here. The lock and earlier awaits can span a character switch, and the
    ---super-admin paths trust `a.superadmin` without `mdt.can`: re-check the caller right before the SQL (mgmt-7 R7-1).
    local function writing(a, fn)
        return admin.departments.change(function()
            if not mdt.current(a) then return nil, 'session_changed' end
            return fn()
        end)
    end

    ---Runs a transaction and publishes the reloads it needs.
    ---@return boolean? ok
    ---@return string? error
    local function commit(a, statements, reloads, duplicate)
        -- Checks elsewhere wait from before the commit until the reload is live (foundation departments.change).
        return writing(a, function()
            local ok, done = pcall(MySQL.transaction.await, statements)
            if not ok then
                if duplicate and tostring(done):find('Duplicate entry', 1, true) then return nil, duplicate end
                error(done, 0)
            end
            if not done then return nil, 'transaction_failed' end
            admin.departments.committed()
            if not publish(reloads) then return nil, 'reload_failed' end
            return true
        end)
    end

    shared.owed = owed
    shared.scheduleRetry = scheduleRetry
    shared.publish = publish
    shared.locked = locked
    shared.committed = committed
    shared.writing = writing
    shared.commit = commit
end
