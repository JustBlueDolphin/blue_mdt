-- The server sends captures to Arkser. Clients receive only a capability flag and the checked image URL.
local serverConfig = require 'config.server'
local validate = require 'server.core.validate'
local access = require 'server.core.access'
local actor = require 'server.core.actor'

local upload = {}

local config = serverConfig.upload

---@type table<string, { permission: string? }>
local purposes = {}

---Registers what a capture is for, and the permission it needs.
---```lua
---mdt.upload.purpose('officer.photo', { permission = 'officers.photo' })
---```
---@param name string
---@param options { permission: string? }
function upload.purpose(name, options)
    purposes[name] = options or {}
end

---@return string?
local function key()
    if type(config.endpoint) ~= 'string' or not config.endpoint:match('^https://') then return nil end
    local value = GetConvar(config.convar, '')
    if not value:find('%S') and config.legacyConvar then
        value = GetConvar(config.legacyConvar, '')
    end
    return value:match('^%s*([^%s%c]+)%s*$')
end

-- Browser files are posted by the Node service, never as large net events.
-- Supply only convar names to the local service. No key enters the web build.
function upload.webConfig()
    if config.endpoint ~= 'https://api.arkser.com/api/v3/file/base64' then return end
    return { convar = config.convar, legacyConvar = config.legacyConvar, maxBytes = math.min(config.maxBytes, 4 * 1024 * 1024) }
end

function upload.capabilities(a)
    if not a.web then return { capture = upload.available() } end
    local settings = upload.webConfig()
    return { capture = false, files = settings ~= nil and key() ~= nil, maxBytes = settings and settings.maxBytes }
end

---Whether the capture button should show.
---@return boolean
function upload.available()
    return key() ~= nil and GetResourceState('screencapture') == 'started'
end

---@param src integer
---@return string? dataUri
---@return string? error
local function screenshot(src)
    local p = promise.new()
    local options = { encoding = config.encoding, quality = config.quality, maxWidth = 1280, maxHeight = 720 }
    local ok = pcall(function()
        exports.screencapture:serverCapture(src, options, function(data) p:resolve(data) end, 'base64')
    end)
    if not ok then return nil end

    SetTimeout(20000, function() p:resolve(nil) end)

    local data = Citizen.Await(p)

    if type(data) ~= 'string' or data == '' then return nil end
    if #data > math.ceil(config.maxBytes / 3) * 4 + 64 then return nil, 'too_large' end
    -- Some capture builds return bare base64 or the non-standard image/jpg spelling.
    if data:sub(1, 5) ~= 'data:' then
        local encoding = config.encoding == 'jpg' and 'jpeg' or config.encoding
        return ('data:image/%s;base64,'):format(encoding) .. data
    end
    local jpg = 'data:image/jpg;base64,'
    if data:sub(1, #jpg) == jpg then
        return 'data:image/jpeg;base64,' .. data:sub(#jpg + 1)
    end
    return data
end

---@param body table
---@param token string
---@return integer status
---@return table? response
local function post(body, token)
    local p = promise.new()

    PerformHttpRequest(config.endpoint, function(status, text)
        p:resolve({ status, text })
    end, 'POST', json.encode(body), {
        ['Content-Type'] = 'application/json',
        ['Authorization'] = token,
    }, { followLocation = false })

    SetTimeout(30000, function() p:resolve({ 0, nil }) end)

    local result = Citizen.Await(p)

    return tonumber(result[1]) or 0, validate.json(result[2], nil)
end

local function approved(url)
    local trusted = (config.imageHost and validate.imageUrl(url, config.imageHost))
        or (config.legacyImageHost and validate.imageUrl(url, config.legacyImageHost))
    return trusted and validate.imageUrl(url)
end

local lastFile = {}
-- Both sides of a file transfer recheck the actor and its specific purpose.
-- The URL comes from the local service, never from the browser's request body.
function upload.browser(a, data)
    if not a.web or not actor.current(a) then return nil, 'no_access' end
    local def = purposes[data.purpose]
    if not def then return nil, 'bad_request' end
    if def.permission and not access.can(a, def.permission) then return nil, 'no_permission' end
    if not upload.webConfig() or not key() then return nil, 'upload_unavailable' end
    if data.finished then
        if not approved(data.url) then return nil, 'upload_host' end
        return { url = data.url }
    end
    local now = os.time()
    for cid, at in pairs(lastFile) do
        if now - at >= config.cooldown then lastFile[cid] = nil end
    end
    if lastFile[a.citizenid] then return nil, 'cooldown' end
    lastFile[a.citizenid] = now
    return true
end

---Uploads a data URI (data:image/...;base64,...) to Arkser and returns its public URL.
---@param dataUri string
---@param filename string
---@param metadata table?
---@return string? url
---@return string? error
function upload.send(dataUri, filename, metadata)
    local token = key()
    if not token then return nil, 'upload_unavailable' end

    local image, err = validate.imageData(dataUri, config.maxBytes)
    if not image then return nil, err end
    local ext = image.mime == 'image/jpeg' and 'jpg' or image.mime:sub(7)
    local status, response = post({
        base64 = dataUri,
        filename = ('%s.%s'):format(filename, ext),
        metadata = metadata and json.encode(metadata) or nil,
    }, token)

    local data = type(response) == 'table' and response.data
    local url = type(data) == 'table' and data.url
    if status < 200 or status >= 300 or type(url) ~= 'string' or (response.status and response.status ~= 'ok') then
        lib.print.warn(('Arkser image upload failed (HTTP %d)'):format(status))
        if status == 401 or status == 403 then return nil, 'upload_auth' end
        if status == 413 then return nil, 'too_large' end
        if status == 429 then return nil, 'upload_limited' end
        return nil, 'upload_failed'
    end

    -- A permitted paste host is not automatically trusted as an upload destination.
    if not approved(url) then
        lib.print.warn('Arkser returned an unapproved image URL. Check upload.imageHost and imageHosts in config/server.lua.')
        return nil, 'upload_host'
    end

    return url
end

local lastCapture = {}

AddEventHandler('playerDropped', function() lastCapture[source] = nil end)

---Takes a screenshot of the player's screen and uploads it.
---@param a MdtActor
---@param purpose string
---@param onCaptured fun()?
---@return string? url
---@return string? error
function upload.capture(a, purpose, onCaptured)
    local def = purposes[purpose]
    if not def then return nil, 'bad_request' end
    if def.permission and not access.can(a, def.permission) then return nil, 'no_permission' end
    if not upload.available() then return nil, 'upload_unavailable' end

    local now = os.time()
    if lastCapture[a.source] and now - lastCapture[a.source] < config.cooldown then return nil, 'cooldown' end
    lastCapture[a.source] = now

    local data, reason = screenshot(a.source)
    if not data then return nil, reason or 'capture_failed' end
    if not actor.current(a) then return nil, 'session_changed' end
    if def.permission and not access.can(a, def.permission) then return nil, 'no_permission' end
    if onCaptured then onCaptured() end

    local filename = ('mdt-%s-%d'):format((purpose:gsub('[^%w]', '-')), now)
    local url, err = upload.send(data, filename, { resource = 'blue_mdt', purpose = purpose })
    if not actor.current(a) then return nil, 'session_changed' end
    return url, err
end

function upload.checkpoint()
    local saved = {}
    for name, def in pairs(purposes) do
        local copy = {}
        for k, v in pairs(def) do copy[k] = v end
        saved[name] = copy
    end
    return function() purposes = saved end
end

return upload
