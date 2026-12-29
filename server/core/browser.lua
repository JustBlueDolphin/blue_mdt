-- Made with AI. Only the local Node service can open a browser session. A pairing
-- code authenticates one character. Roles and duty always come from Qbox and the MDT.
local mdt = require 'server.mdt'
local actor = require 'server.core.actor'
local api = require 'server.core.api'
local docs = require 'server.core.docs'
local browser = {}
local resource = GetCurrentResourceName()
local prefix = 'blue_mdt:web:'
local ready, origin, sequence, tailscale, localPort = false, nil, 0, false, nil
local pending, sessions, offline = {}, {}, {}

local function listen(name, fn)
    -- Resource-local events only. None of the HTTP bridge is registered for the network.
    AddEventHandler(prefix .. name, function(...)
        local caller = GetInvokingResource()
        if not caller or caller == resource then fn(...) end
    end)
end

local function fail(reason) return { ok = false, error = reason } end
local function ok(data) return { ok = true, data = data } end

local function eligible(a)
    return ready and a and not a.web and a.member and #a.departments > 0
        and (not tailscale or a.onduty == true)
end

function browser.status(a)
    if ready and a and not a.web and a.member then
        return { origin = origin, canPair = eligible(a), tailscale = tailscale }
    end
end

listen('issued', function(id, raw)
    local waiter = pending[id]
    if waiter then
        pending[id] = nil
        waiter:resolve(mdt.validate.json(raw, {}))
    end
end)

function browser.issue(a)
    if not eligible(a) or api.isOpen(a.source) ~= 'mdt' or not actor.current(a) then return nil, 'no_access' end
    local player = exports.qbx_core:GetPlayer(a.source)
    local data = player and player.PlayerData
    if not data or data.citizenid ~= a.citizenid or type(data.license) ~= 'string' or data.license == ''
        or (tailscale and (not data.job or data.job.onduty ~= true)) then
        return nil, 'no_access'
    end
    sequence = sequence + 1
    local id, waiter = sequence, promise.new()
    pending[id] = waiter
    SetTimeout(5000, function()
        if pending[id] then pending[id] = nil; waiter:resolve({}) end
    end)
    TriggerEvent(prefix .. 'issue', id, json.encode({ citizenid = a.citizenid, license = data.license }))
    local result = Citizen.Await(waiter)
    if not actor.current(a) or not eligible(a) then return nil, 'session_changed' end
    if type(result.code) ~= 'string' or #result.code ~= 12 then return nil, 'web_unavailable' end
    return { code = result.code, expiresIn = result.expiresIn }
end

mdt.callback('web.upload', { custom = true, cost = 2, reason = 'The local image service checks file upload permission and the returned image host.' }, mdt.upload.browser)
mdt.callback('web.pair', { custom = true, cost = 4, reason = 'Only an active member using their own in-game tablet may pair.' }, browser.issue)
mdt.callback('web.revoke', { custom = true, offDuty = true, reason = 'A player can revoke their own paired devices and codes.' }, function(a)
    if not ready or a.web or api.isOpen(a.source) ~= 'mdt' or not actor.current(a) then return nil, 'no_access' end
    TriggerEvent(prefix .. 'revoke', a.citizenid)
    return true
end)

-- A record of the fields used to authorise the request. Do not retain a mutable
-- reference to PlayerData. FiveM player IDs can be reassigned on disconnect.
local function snapshot(identity)
    if type(identity) ~= 'table' or not mdt.validate.citizenid(identity.citizenid)
        or type(identity.license) ~= 'string' or identity.license == '' then return end
    local cid = identity.citizenid
    local player = exports.qbx_core:GetPlayerByCitizenId(cid)
    local data = player and player.PlayerData
    local src = data and tonumber(data.source)
    local job, info
    if data then
        if not src or src < 1 or actor.isBrowser(src) or data.citizenid ~= cid or data.license ~= identity.license then return end
        job, info = data.job, data.charinfo
    elseif not tailscale and next(offline) then
        -- Operators can allow a paired desk session to continue after the game
        -- disconnects. Check the saved primary job AND its current Qbox membership.
        local row = MySQL.single.await([[
            SELECT p.license, p.charinfo, p.job, g.grade
            FROM players p JOIN player_groups g ON g.citizenid = p.citizenid
                AND g.type = 'job' AND g.`group` = JSON_VALUE(p.job, '$.name')
            WHERE p.citizenid = ? LIMIT 1]], { cid })
        if not row or row.license ~= identity.license or exports.qbx_core:GetPlayerByCitizenId(cid) then return end
        local saved = mdt.validate.json(row.job, {})
        if not offline[saved.name] then return end
        local definition = exports.qbx_core:GetJob(saved.name)
        local level = tonumber(row.grade)
        local grade = definition and definition.grades and definition.grades[level]
        if not grade then return end
        job = { name = saved.name, label = definition.label, grade = { level = level, name = grade.name }, onduty = false }
        info = mdt.validate.json(row.charinfo, {})
    end
    if not job or type(job.name) ~= 'string' or not job.grade or type(job.grade.level) ~= 'number' then return end
    if tailscale and job.onduty ~= true then return end
    info = info or {}
    return {
        citizenid = cid, license = identity.license,
        charinfo = { firstname = info.firstname, lastname = info.lastname },
        job = { name = job.name, label = job.label, onduty = job.onduty == true,
            grade = { level = job.grade.level, name = job.grade.name } },
    }, src
end

local function close(src)
    if not actor.isBrowser(src) or not sessions[src] then return end
    sessions[src] = nil
    api.releaseBrowser(src)
    actor.unbindBrowser(src)
    docs.disconnect(src)
end
listen('close', close)

local function refresh(src, slot)
    local data, player = snapshot(slot.identity)
    if not data or sessions[src] ~= slot then return end
    actor.bindBrowser(src, data, player, not player)
    local a = actor.get(src)
    if not a or not a.web or not a.member or #a.departments == 0 then return end
    if a.webDesk and (not a.primary or not a.memberships[a.primary].viaJob) then return end
    return a
end

-- Actions depending on a physical position, a live game client or tablet
-- credentials stay in FiveM. They cannot be re-enabled by changing the web UI.
local gameOnly = {
    ['mdt.close'] = true, ['mdt.publicSession'] = true, ['upload.capture'] = true,
    ['units.setStatus'] = true, ['pd.hire'] = true,
    ['records.nearby'] = true, ['records.here'] = true, ['records.reports.front'] = true,
    ['records.dispatch.get'] = true, ['vehicles.impound.resolve'] = true,
    ['vehicles.impound.create'] = true, ['vehicles.impound.release'] = true,
    ['vehicles.weapon.observe'] = true, ['people.saveSettings'] = true,
    ['people.sentence'] = true, ['people.collectFine'] = true, ['people.applyJail'] = true,
}

local function request(payload)
    if not ready or type(payload) ~= 'table' then return fail('web_session') end
    local op, src = payload.op, payload.src
    if op == 'characters' then
        local data = snapshot(payload.identity)
        if not data then return fail('no_access') end
        return ok({ characters = { {
            citizenid = data.citizenid, jobLabel = data.job.label, gradeLabel = data.job.grade.name,
            name = ('%s %s'):format(data.charinfo.firstname or '', data.charinfo.lastname or ''):match('^%s*(.-)%s*$'),
        } } })
    end
    if not actor.isBrowser(src) then return fail('web_session') end
    if op == 'select' then
        if sessions[src] or type(payload.identity) ~= 'table' or payload.citizenid ~= payload.identity.citizenid then
            return fail('no_access')
        end
        sessions[src] = { identity = payload.identity }
    elseif op ~= 'call' and op ~= 'awareness' and op ~= 'image' and op ~= 'imageResult' then
        return fail('bad_request')
    end
    local slot = sessions[src]
    if not slot or not refresh(src, slot) then
        close(src)
        return fail('web_session')
    end
    if op == 'select' then
        local reply = api.invoke('mdt.session', src, {})
        if not reply.ok then close(src) end
        return reply
    end
    if api.isOpen(src) ~= 'mdt' then return fail('web_session') end
    if op == 'image' or op == 'imageResult' then
        return api.invoke('web.upload', src, { purpose = payload.purpose, finished = op == 'imageResult', url = payload.url })
    end
    if op == 'awareness' then
        docs.awareness(src, payload.room, payload.update)
        return ok(true)
    end
    local name = payload.name
    if type(name) ~= 'string' or gameOnly[name] or name:match('^web%.') or name:match('^dispatch%.') then
        return fail('game_only')
    end
    return api.invoke(name, src, payload.data)
end

listen('request', function(id, raw)
    if type(id) ~= 'number' then return end
    local payload = mdt.validate.json(raw, {})
    local success, result = pcall(function() return json.encode(request(payload)) end)
    if not success then
        if payload.op == 'select' then close(payload.src) end
        lib.print.error('Browser request failed. No credentials or request body were logged.')
        result = json.encode(fail('server_error'))
    end
    TriggerEvent(prefix .. 'response', id, result)
end)

listen('ready', function(value)
    ready = origin ~= nil and value == true
    if not ready then
        for src in pairs(sessions) do close(src) end
    elseif tailscale then
        lib.print.info(('Private browser listener ready on 127.0.0.1:%d. Verify Tailscale Serve and the staff grant before pairing.'):format(localPort))
    end
end)

function browser.start()
    local config = mdt.config.web or {}
    local mode = GetConvar('blue_mdt_web', config.enabled == true and '1' or '0')
    if mode == '0' then return end
    if mode ~= '1' and mode ~= 'tailscale' then
        lib.print.error('Unknown blue_mdt_web setting. Use 0, tailscale or 1. Browser access is disabled.')
        return
    end
    local port = tonumber(GetConvar('blue_mdt_web_port', tostring(config.port or 5215)))
    if not port or port < 1 or port > 65535 or port % 1 ~= 0 then
        lib.print.error('Invalid blue_mdt_web_port. Browser access is disabled.')
        return
    end
    local jobs = GetConvar('blue_mdt_web_offline_jobs', '')
    local address = GetConvar('blue_mdt_web_origin', 'http://127.0.0.1:' .. port)
    if mode == 'tailscale' then
        if address == 'https://mdt.example-network.ts.net' or not address:match('^https://[%w%-]+%.[%w%-]+%.ts%.net$') then
            lib.print.error('Browser access is disabled. Set blue_mdt_web_origin to the exact Tailscale Serve HTTPS address without a trailing slash.')
            return
        end
        if jobs ~= '' then
            lib.print.error('Browser access is disabled. Remove blue_mdt_web_offline_jobs for on-duty Tailscale access.')
            return
        end
    elseif address:match('%.ts%.net$') then
        lib.print.error('Browser access is disabled. Use set blue_mdt_web tailscale and the staff grant in docs/BROWSER.md for a ts.net address.')
        return
    end
    tailscale, origin, localPort = mode == 'tailscale', address, port
    for job in jobs:gmatch('[%w_%-]+') do offline[job] = true end
    TriggerEvent(prefix .. 'start', json.encode({
        origin = origin, port = port, name = config.name or 'Public Safety MDT', tailscale = tailscale,
        idleMinutes = 30, maxHours = 8, imageHosts = mdt.config.imageHosts, upload = mdt.upload.webConfig(),
    }))
    -- Recheck duty and access even when a viewer is idle in an open document.
    CreateThread(function()
        while true do
            Wait(5000)
            local checking = {}
            for src, slot in pairs(sessions) do checking[src] = slot end
            for src, slot in pairs(checking) do
                if sessions[src] == slot then
                    local success, a = pcall(refresh, src, slot)
                    if not success or not a then
                        close(src)
                        TriggerEvent(prefix .. 'expired', src)
                    end
                end
            end
        end
    end)
end

return browser
