-- The client picks a deal and roles. Only the server's penal code and current
-- settings supply the multipliers. All money and time arithmetic is integral.
local classes <const> = { 'felony', 'misdemeanor', 'infraction' }
local roles <const> = { principal = true, accomplice = true, accessory = true }
local settings <const> = { type = 'people_settings', id = 'negotiations' }
local fields <const> = { 'jail', 'fine', 'parole', 'points', 'licencePoints' }

local function array(t, max)
    if type(t) ~= 'table' or #t > max then return false end
    local n = 0
    for k in pairs(t) do
        if type(k) ~= 'number' or k % 1 ~= 0 or k < 1 or k > #t then return false end
        n = n + 1
    end
    return n == #t
end

-- Settings are decimal multipliers to two places. Convert once before
-- multiplying, so e.g. 0.29 x 100 is always 29 on both Lua and JavaScript.
local function percent(n) return math.floor(n * 100 + 0.5) end
local function factor(n)
    if type(n) == 'number' and n >= 0 and n <= 1 and n == percent(n) / 100 then return n end
end
local function scale(value, multiplier) return value * percent(multiplier) // 100 end
local function defaults()
    local rules = { version = 0, deals = {}, classes = {} }
    for _, class in ipairs(classes) do
        rules.classes[class] = { accomplice = 1, accessory = 1, parole = 0 }
    end
    return rules
end

return function(mdt, mayCreate)
    local v = mdt.validate
    mdt.permission('sentences.negotiate', 'Negotiate sentences',
        'Select a plea deal or set a charge to accomplice or accessory when recording a sentence.', { category = 'People' })
    mdt.permission('sentences.adjust', 'Adjust individual charges',
        'Lower individual fines or jail terms and set RP parole, points and licence points. Requires a reason.', { category = 'People' })
    mdt.permission('people.negotiations', 'Configure plea deals',
        'Manage shared plea deals and class multipliers in People settings. Also requires Manage People settings.', { category = 'People' })

    local function validate(raw)
        if type(raw) ~= 'table' or not array(raw.deals, 20) or type(raw.classes) ~= 'table' then return end
        local rules = defaults()
        rules.version = v.int(raw.version, 0, 2147483647)
        if not rules.version then return end
        local keys, names = {}, {}
        for i, deal in ipairs(raw.deals) do
            if type(deal) ~= 'table' then return end
            local name, id = v.text(deal.name, 60), v.id(deal.id)
            if not name or name ~= deal.name or name:find('%c') or not id or id ~= deal.id or keys[id] or names[name:lower()]
                or not factor(deal.time) or not factor(deal.fine) or type(deal.enabled) ~= 'boolean' then return end
            keys[id], names[name:lower()] = true, true
            rules.deals[i] = { id = id, name = name, enabled = deal.enabled, time = deal.time, fine = deal.fine }
        end
        for key, values in pairs(raw.classes) do
            if not rules.classes[key] or type(values) ~= 'table' then return end
            for field, value in pairs(values) do
                if rules.classes[key][field] == nil or not factor(value) then return end
                rules.classes[key][field] = value
            end
        end
        return rules
    end

    local function load()
        local row = MySQL.single.await('SELECT terms FROM blue_mdt_people_settings WHERE id=?', { settings.id })
        if not row then return defaults() end
        local rules = validate(v.json(row.terms, nil))
        if not rules then return nil, 'terms_unavailable' end
        return rules
    end
    local function manages(a)
        local ref = mdt.records.envelope(settings.type, settings.id) and settings or nil
        return mayCreate(a, 'people.manage') and mayCreate(a, 'people.negotiations')
            and (not ref or mdt.can(a, 'people.manage', ref) and mdt.can(a, 'people.negotiations', ref))
    end
    mdt.callback('people.negotiationSettings', { perm = 'people.negotiations', read = true }, function(a)
        local rules, err = load()
        if not manages(a) then return nil, 'no_permission' end
        return rules, err
    end)
    mdt.callback('people.saveNegotiations', { perm = 'people.negotiations' }, function(a, data)
        local rules = validate(data)
        if not rules or rules.version == 2147483647 then return nil, 'bad_request' end
        return mdt.records.lockMany({ { settings.type, settings.id } }, function()
            if not manages(a) then return nil, 'no_permission' end
            local current, err = load()
            if not current then return nil, err end
            if rules.version ~= current.version then return nil, 'stale' end
            rules.version = current.version + 1
            local write = mdt.records.envelope(settings.type, settings.id) and mdt.records.update or mdt.records.create
            local ok, why = write(a, settings.type, settings.id, { {
                query = 'INSERT INTO blue_mdt_people_settings (id,terms) VALUES (?,?) ON DUPLICATE KEY UPDATE terms=VALUES(terms)',
                values = { settings.id, json.encode(rules) },
            } }, { check = function(live) return manages(live), 'no_permission' end })
            if not ok then return nil, why end
            mdt.revisions.save(a, settings.type, settings.id, rules, { summary = 'Plea deals and charge multipliers saved' })
            mdt.audit.log(a, { action = 'people.saveNegotiations', record = settings, details = { version = rules.version, deals = #rules.deals } })
            return rules
        end)
    end)

    mdt.callback('people.negotiations', { perm = 'sentences.create', read = true }, function(a)
        local rules, err = load()
        if not mayCreate(a, 'sentences.create') or not mdt.can(a, 'people.view') then return nil, 'no_permission' end
        if not rules then return nil, err end
        local canNegotiate = mayCreate(a, 'sentences.negotiate')
        local deals = {}
        for _, deal in ipairs(rules.deals) do
            if canNegotiate and deal.enabled then deals[#deals + 1] = deal end
        end
        return { version = rules.version, classes = rules.classes, deals = deals,
            canNegotiate = canNegotiate, canAdjust = mayCreate(a, 'sentences.adjust'), canReduce = mayCreate(a, 'sentences.reduce') }
    end)

    -- One decision for every reviewed row, even when two report rows refer
    -- to the same penal code id. Never accept amounts from the proof itself.
    local function calculate(a, data, copies, link, reduction)
        local rules, err = load()
        if not rules then return nil, err end
        local input = data.negotiation
        local source = link and link.source.rows or copies
        local choices, catalog, deal, note = {}, {}, nil, ''
        for _, c in ipairs(copies) do catalog[c.id] = c end
        if input ~= nil then
            if type(input) ~= 'table' or not array(input.lines, 60) or #input.lines ~= #source
                or type(input.preview) ~= 'table' then return nil, 'bad_request' end
            if input.version ~= rules.version then return nil, 'terms_changed' end
            if input.deal ~= nil then
                for _, item in ipairs(rules.deals) do
                    if item.enabled and item.id == input.deal then deal = item end
                end
                if not deal then return nil, 'terms_changed' end
            end
            note = v.text(input.note == nil and '' or input.note, 501, true)
            if not note or utf8.len(note) > 500 then return nil, 'bad_request' end
            for _, choice in ipairs(input.lines) do
                local id = type(choice) == 'table' and v.id(choice.id)
                if not id or choices[id] then return nil, 'bad_request' end
                choices[id] = choice
            end
        end

        local out = { version = rules.version, officer = v.text(a.name, 100), deal = deal, note = note, reduction = reduction,
            lines = {}, fine = 0, jail = 0, parole = 0, points = 0, licencePoints = 0 }
        local negotiated, edited, financial = deal ~= nil, false, false
        for i, row in ipairs(source) do
            local id = tostring(row.id)
            local c = catalog[link and row.chargeId or row.id]
            local choice = choices[id] or {}
            if not c then return nil, 'charge_unavailable' end
            if input and not choices[id] then return nil, 'bad_request' end
            if link and row.class and row.class ~= c.class then return nil, 'charge_unavailable' end
            local role = choice.role == nil and 'principal' or v.enum(choice.role, roles)
            local class = rules.classes[c.class]
            if not role or not class then return nil, 'bad_request' end
            if role ~= 'principal' then negotiated = true end
            local multiplier = role == 'principal' and 1 or class[role]
            local line = { id = id, code = c.code, title = c.title, class = c.class, count = row.count,
                role = role, factor = multiplier, paroleFactor = class.parole,
                fine = scale(c.fine * row.count, multiplier), jail = scale(c.jail_months * row.count, multiplier),
                points = 0, licencePoints = c.points * row.count }
            for _, field in ipairs(fields) do
                if field == 'parole' then line.parole = scale(line.jail, class.parole) end
                if choice[field] ~= nil then
                    local moneyOrTime = field == 'fine' or field == 'jail'
                    local max = moneyOrTime and line[field] or field == 'parole' and 99999 or 10000
                    local n = v.int(choice[field], 0, max)
                    if not n then return nil, 'bad_adjustment' end
                    line[field], line.edited, edited = n, true, true
                    if moneyOrTime then financial = true end
                end
                out[field] = out[field] + line[field]
            end
            out.lines[i] = line
        end
        if reduction > 0 and (negotiated or financial) then return nil, 'reduction_conflict' end
        if edited and note == '' then return nil, 'reason_required' end
        if out.parole > 99999 then return nil, 'bad_adjustment' end
        out.before = { fine = out.fine, jail = out.jail }
        out.fine = deal and scale(out.fine, deal.fine) or out.fine * (100 - reduction) // 100
        out.jail = deal and scale(out.jail, deal.time) or out.jail * (100 - reduction) // 100
        if input then
            for _, field in ipairs(fields) do
                if input.preview[field] ~= out[field] then return nil, 'terms_changed' end
            end
        end
        -- Checked once before creating anything, then again on the live actor
        -- inside the same record lock as the sentence insert.
        local function allowed(live)
            return mayCreate(live, 'sentences.create')
                and (reduction == 0 or mayCreate(live, 'sentences.reduce'))
                and (not negotiated or mayCreate(live, 'sentences.negotiate'))
                and (not edited or mayCreate(live, 'sentences.adjust'))
                and (note == '' or negotiated or edited or mayCreate(live, 'sentences.negotiate') or mayCreate(live, 'sentences.adjust'))
        end
        if not allowed(a) then return nil, 'no_permission' end
        return out, function(live)
            local current, why = load()
            if not current then return false, why end
            if current.version ~= rules.version then return false, 'terms_changed' end
            return allowed(live), 'no_permission'
        end
    end
    return calculate
end
