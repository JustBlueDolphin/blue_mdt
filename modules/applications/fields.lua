-- Made with AI. Reject oversized and malformed drafts or answers without truncating them.
local mdt = require 'server.mdt'
local fields = {}
local modes = {
    audience = { everyone = true, jobs = true, roles = true },
    editors = { owner = true, department = true, roles = true },
    viewers = { reviewers = true, department = true, roles = true },
}
local types = { short = 160, long = 2000, choice = 100, multiple = 100, yesno = 3, number = 16, date = 10 }

function fields.number(value, minimum)
    if type(value) == 'number' then return mdt.validate.int(value, minimum or 1, 4294967295) end
end

function fields.text(value, limit, optional, multiline)
    if value == nil and optional then return '' end
    if type(value) ~= 'string' or #value > limit * 4 or value:find('[%z\1-\8\11\12\14-\31\127]')
        or not multiline and value:find('%c') then return end
    local clean = value:match('^%s*(.-)%s*$')
    local n = utf8.len(clean)
    if n and n <= limit and (optional or n > 0) then return clean end
end

local function array(values, low, high)
    if type(values) ~= 'table' then return false end
    local size = 0
    for key in pairs(values) do
        if type(key) ~= 'number' or key < 1 or key > high or not math.tointeger(key) then return false end
        size = size + 1
    end
    if size < low or size > high then return false end
    for i = 1, size do if values[i] == nil then return false end end
    return true
end

local function group(input, scope, allowed)
    if type(input) ~= 'table' or not modes[scope][input.mode] then return end
    local mode, ids = input.mode, {}
    if mode == 'jobs' or mode == 'roles' then
        if not array(input.ids, 1, 64) then return end
        local choices = scope == 'audience' and allowed[mode] or allowed.localRoles
        local seen = {}
        for i, id in ipairs(input.ids) do
            if not choices[id] or seen[id] then return end
            seen[id], ids[i] = true, id
        end
        table.sort(ids)
    elseif input.ids ~= nil and not array(input.ids, 0, 0) then
        return
    end
    return { mode = mode, ids = ids }
end

function fields.same(left, right)
    if left.mode ~= right.mode or #left.ids ~= #right.ids then return false end
    for i, id in ipairs(left.ids) do if id ~= right.ids[i] then return false end end
    return true
end

local function question(raw)
    if type(raw) ~= 'table' or not types[raw.kind] or type(raw.required) ~= 'boolean' then return end
    local label = fields.text(raw.label, 160)
    if not label then return end
    local options, seen = {}, {}
    if raw.kind == 'choice' or raw.kind == 'multiple' then
        if not array(raw.options, 2, 12) then return end
        for i, option in ipairs(raw.options) do
            local s = fields.text(option, 100)
            if not s or seen[s:lower()] then return end
            options[i], seen[s:lower()] = s, true
        end
    end
    return { kind = raw.kind, label = label, required = raw.required, options = options }
end

function fields.definition(data, allowed)
    local title = fields.text(data.title, 100)
    local description = fields.text(data.description, 1000, true, true)
    if not title or not description or not array(data.questions, 1, 20) then return end
    local questions = {}
    for i, raw in ipairs(data.questions) do
        questions[i] = question(raw)
        if not questions[i] then return end
    end
    local audience = group(data.audience, 'audience', allowed)
    local editors = group(data.editors, 'editors', allowed)
    local viewers = group(data.viewers, 'viewers', allowed)
    if audience and editors and viewers then
        return { title = title, description = description, questions = questions,
            audience = audience, editors = editors, viewers = viewers }
    end
end

local function date(value)
    local y, m, d = value:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
    if not y then return false end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    local leap = y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)
    local days = { 31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    return y > 0 and days[m] and d >= 1 and d <= days[m]
end

local function answer(q, value)
    if value == nil and not q.required then return '' end
    if q.kind == 'multiple' then
        if not array(value, q.required and 1 or 0, #q.options) then return end
        local chosen, values = {}, {}
        for _, option in ipairs(value) do
            if type(option) ~= 'string' or chosen[option] then return end
            chosen[option] = true
        end
        for _, option in ipairs(q.options) do if chosen[option] then values[#values + 1] = option end end
        if #values == #value then return values end
        return
    end
    local s = fields.text(value, types[q.kind], not q.required, q.kind == 'long')
    if not s or s == '' then return s end
    if q.kind == 'yesno' and s ~= 'Yes' and s ~= 'No' then return end
    if q.kind == 'number' and not (s:match('^%-?%d+$') or s:match('^%-?%d+%.%d+$')) then return end
    if q.kind == 'date' and not date(s) then return end
    if q.kind == 'choice' then
        for _, option in ipairs(q.options) do if s == option then return s end end
        return
    end
    return s
end

function fields.snapshot(questions, answers)
    if not array(questions, 1, 20) or type(answers) ~= 'table' then return end
    local result, accepted = {}, {}
    for i, q in ipairs(questions) do
        local field = 'q' .. i
        accepted[field] = true
        local value = answer(q, answers[field])
        if value == nil then return end
        result[i] = { id = field, label = q.label, kind = q.kind, answer = value }
    end
    for key in pairs(answers) do if not accepted[key] then return end end
    return result
end

function fields.page(data)
    if data.page ~= nil and (not fields.number(data.page) or data.page > 100000) then return end
    if data.perPage ~= nil and (not fields.number(data.perPage) or data.perPage > 50) then return end
    local query = fields.text(data.query, 80, true)
    if not query then return end
    return data.page or 1, data.perPage or 20, query:lower()
end

return fields
