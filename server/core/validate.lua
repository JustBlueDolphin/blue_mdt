-- Turns untrusted client values into safe ones. Every helper returns nil when the value is unusable.
local serverConfig = require 'config.server'

local validate = {}

---Trimmed text, at most `max` characters (UTF-8 aware), with control characters removed.
---@param value any
---@param max integer
---@param allowEmpty boolean?
---@return string?
function validate.text(value, max, allowEmpty)
    if type(value) ~= 'string' then return nil end

    value = value:gsub('[\0-\8\11\12\14-\31\127]', ''):match('^%s*(.-)%s*$')

    if utf8.len(value) == nil then return nil end
    if utf8.len(value) > max then value = value:sub(1, utf8.offset(value, max + 1) - 1) end
    if value == '' and not allowEmpty then return nil end

    return value
end

---@param value any
---@param min integer?
---@param max integer?
---@return integer?
function validate.int(value, min, max)
    value = tonumber(value)
    if not value or value ~= value or value % 1 ~= 0 then return nil end
    if (min and value < min) or (max and value > max) then return nil end

    return math.tointeger(value)
end

---@param value any
---@return boolean
function validate.bool(value)
    return value == true or value == 1
end

---@generic T
---@param value any
---@param allowed table<T, any>
---@return T?
function validate.enum(value, allowed)
    if value ~= nil and allowed[value] ~= nil then return value end
end

---A citizenid shape (letters and digits). Never proof the person exists.
---@param value any
---@return string?
function validate.citizenid(value)
    if type(value) == 'string' and #value <= 50 and value:match('^%w+$') then return value end
end

---A record id: digits, letters, dash, underscore, colon and dot.
---@param value any
---@return string?
function validate.id(value)
    if type(value) == 'number' then value = tostring(math.tointeger(value) or '') end
    if type(value) == 'string' and #value > 0 and #value <= 64 and value:match('^[%w%-_:%.]+$') then return value end
end

---#rrggbb
---@param value any
---@return string?
function validate.colour(value)
    if type(value) == 'string' and value:match('^#%x%x%x%x%x%x$') then return value:lower() end
end

---A list of values, each passed through `each`; duplicates and failures are dropped.
---@param value any
---@param max integer
---@param each fun(v: any): any
---@return any[]
function validate.list(value, max, each)
    local out, seen = {}, {}
    if type(value) ~= 'table' then return out end

    for i = 1, math.min(#value, max) do
        local v = each(value[i])

        if v ~= nil and not seen[v] then
            seen[v] = true
            out[#out + 1] = v
        end
    end

    return out
end

---An HTTPS URL with an exact host allowlist. Parse the entire authority before trusting it.
function validate.imageUrl(value, exactHost)
    if type(value) ~= 'string' or #value > 512 or value:find('[%s"\'<>\\%c]') then return nil end
    local authority = value:match('^https://([^/?#]+)')
    if not authority or authority:find('@', 1, true) then return nil end
    local host, port = authority:match('^([%w%.%-]+):(%d+)$')
    if not host then host = authority:match('^([%w%.%-]+)$') end
    if not host or port and port ~= '443' or host:find('%.%.') or host:sub(1, 1) == '.' or host:sub(-1) == '.' then return nil end
    host = host:lower()
    if exactHost then return host == exactHost:lower() and value or nil end
    local hosts = serverConfig.imageHosts
    if not hosts then return value end
    for _, allowed in ipairs(hosts) do if host == allowed:lower() then return value end end
end

-- Strict base64 decoding, including padding and canonical trailing bits.
function validate.imageData(dataUri, maxBytes)
    if type(dataUri) ~= 'string' or #dataUri > math.ceil(maxBytes / 3) * 4 + 64 then return nil, 'too_large' end
    local mime, raw = dataUri:match('^data:(image/[%w]+);base64,([A-Za-z0-9+/=]+)$')
    if not raw or #raw % 4 ~= 0 or raw:find('=[^=]') or raw:find('===', 1, true) then return nil, 'bad_image' end
    local alphabet, out = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/', {}
    local padding = raw:sub(-2) == '==' and 2 or raw:sub(-1) == '=' and 1 or 0
    local size = #raw / 4 * 3 - padding
    if size > maxBytes then return nil, 'too_large' end
    local last = alphabet:find(raw:sub(#raw - padding, #raw - padding), 1, true)
    if not last or padding == 2 and (last - 1) % 16 ~= 0 or padding == 1 and (last - 1) % 4 ~= 0 then return nil, 'bad_image' end
    -- Decode at most twelve bytes for PNG/JPEG/WEBP magic; never decode the entire capture in Lua.
    for i = 1, math.min(#raw, 16), 4 do
        local a = (alphabet:find(raw:sub(i, i), 1, true) or 1) - 1
        local b = (alphabet:find(raw:sub(i + 1, i + 1), 1, true) or 1) - 1
        local c = (alphabet:find(raw:sub(i + 2, i + 2), 1, true) or 1) - 1
        local d = (alphabet:find(raw:sub(i + 3, i + 3), 1, true) or 1) - 1
        out[#out + 1] = string.char((a << 2) | (b >> 4), ((b & 15) << 4) | (c >> 2), ((c & 3) << 6) | d)
    end
    local bytes = table.concat(out):sub(1, size)
    local detected = bytes:sub(1, 8) == '\137PNG\13\10\26\10' and 'image/png'
        or bytes:sub(1, 3) == '\255\216\255' and 'image/jpeg'
        or bytes:sub(1, 4) == 'RIFF' and bytes:sub(9, 12) == 'WEBP' and 'image/webp'
    if not detected or detected ~= mime then return nil, 'bad_image' end
    return { mime = mime, raw = raw, size = size }
end

---@class MdtPage
---@field page integer
---@field perPage integer
---@field offset integer

---Page and page size from a payload, capped by limits.pageSize.
---@param data table?
---@param default integer?
---@return MdtPage
function validate.page(data, default)
    data = type(data) == 'table' and data or {}

    local cap = serverConfig.limits.pageSize
    local perPage = validate.int(data.perPage, 1, cap) or math.min(default or 25, cap)
    local page = validate.int(data.page, 1, 100000) or 1

    return { page = page, perPage = perPage, offset = (page - 1) * perPage }
end

---@param rows table[]
---@param total integer
---@param page MdtPage
---@return { rows: table[], total: integer, page: integer, perPage: integer }
function validate.pageResult(rows, total, page)
    return { rows = rows, total = total or #rows, page = page.page, perPage = page.perPage }
end

---Escapes LIKE wildcards in a search term and wraps it in %...%.
---@param value string
---@return string
function validate.like(value)
    return '%' .. value:gsub('[%%_\\]', '\\%0') .. '%'
end

---Decodes a JSON column, or returns the fallback.
---@param value any
---@param fallback any
---@return any
function validate.json(value, fallback)
    if type(value) ~= 'string' or value == '' then return fallback end

    local ok, decoded = pcall(json.decode, value)

    return ok and decoded or fallback
end

return validate
