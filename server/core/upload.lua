-- Photos: a screenshot through the installed screencapture resource, uploaded
-- server-side to FiveManage. The API key stays in the convar and never leaves the server. Without the key
-- or a screenshot resource, capture is unavailable and the NUI only offers pasting an image URL.
local serverConfig = require 'config.server'
local validate = require 'server.core.validate'
local access = require 'server.core.access'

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
    local value = GetConvar(config.convar, '')
    return value ~= '' and value or nil
end

---@return 'screencapture'|nil
local function screenshotResource()
    if GetResourceState('screencapture') == 'started' then return 'screencapture' end

end

---Whether the capture button should show.
---@return boolean
function upload.available()
    return key() ~= nil and screenshotResource() ~= nil
end

---@param src integer
---@return string? dataUri
local function screenshot(src)
    local resource = screenshotResource()
    if not resource then return nil end

    local p = promise.new()
    local options = { encoding = config.encoding, quality = config.quality, maxWidth = 1280, maxHeight = 720 }

    exports.screencapture:serverCapture(src, options, function(data) p:resolve(data) end, 'base64')

    SetTimeout(20000, function() p:resolve(nil) end)

    local data = Citizen.Await(p)

    return type(data) == 'string' and data or nil
end

---@param body table
---@return integer status
---@return table? response
local function post(body)
    local p = promise.new()

    PerformHttpRequest(config.endpoint, function(status, text)
        p:resolve({ status, text })
    end, 'POST', json.encode(body), {
        ['Content-Type'] = 'application/json',
        ['Authorization'] = key(),
    })

    SetTimeout(30000, function() p:resolve({ 0, nil }) end)

    local result = Citizen.Await(p)

    return result[1], validate.json(result[2], nil)
end

---Uploads a data URI (data:image/...;base64,...) to FiveManage and returns its public URL.
---@param dataUri string
---@param filename string
---@param metadata table?
---@return string? url
---@return string? error
function upload.send(dataUri, filename, metadata)
    if not key() then return nil, 'upload_unavailable' end

    local image, err = validate.imageData(dataUri, config.maxBytes)
    if not image then return nil, err end
    local mime, raw = image.mime, image.raw

    local ext = mime:match('/(%w+)$') or 'jpg'
    local body = { base64 = dataUri, filename = ('%s.%s'):format(filename, ext == 'jpeg' and 'jpg' or ext), metadata = json.encode(metadata or {}) }

    local status, response = post(body)

    -- The API may want bare base64 rather than a data URI.
    if status == 400 then
        body.base64 = raw
        status, response = post(body)
    end

    local url = response and response.data and response.data.url

    if status < 200 or status >= 300 or type(url) ~= 'string' then
        lib.print.warn(('FiveManage upload failed (HTTP %s)'):format(status))
        return nil, 'upload_failed'
    end

    if not validate.imageUrl(url, config.imageHost) then return nil, 'bad_url' end

    return url
end

local lastCapture = {}

AddEventHandler('playerDropped', function() lastCapture[source] = nil end)

---Takes a screenshot of the player's screen and uploads it.
---@param a MdtActor
---@param purpose string
---@return string? url
---@return string? error
function upload.capture(a, purpose)
    local def = purposes[purpose]
    if not def then return nil, 'bad_request' end
    if def.permission and not access.can(a, def.permission) then return nil, 'no_permission' end
    if not upload.available() then return nil, 'upload_unavailable' end

    local now = os.time()
    if lastCapture[a.source] and now - lastCapture[a.source] < config.cooldown then return nil, 'cooldown' end
    lastCapture[a.source] = now

    local data = screenshot(a.source)
    if not data then return nil, 'capture_failed' end

    return upload.send(data, ('mdt-%s-%d'):format((purpose:gsub('[^%w]', '-')), now),{ resource = 'blue_mdt', purpose = purpose, by = a.citizenid })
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
