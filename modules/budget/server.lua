-- The city owns the ledger and every state transition. The MDT owns the viewer, scope and audit.
local mdt = require 'server.mdt'
local v = mdt.validate
local jobs = { police = 'LSPD', bcso = 'BCSO', sasp = 'SASP', ambulance = 'EMS',
    hospital = 'Pillbox Medical', judge = 'Department of Justice', cityhall = 'City Hall' }
local tax = { sales = true, vehicle = true, fuel = true, property = true, income = true }
local shares = { fine = true, court = true }
local states = { open = true, judge = true, paid = true, refused = true }
local offline = 'The city budget is unavailable while City Hall is offline. Try again later.'
local changed = 'Someone changed this record. Reopen it to see the latest figures.'
local silent = { silent = true }

local function permission(name, label, description, default)
    mdt.permission('budget.' .. name, label, description, { category = 'City budget', default = default })
end
-- The registry accepts one permission per navigation entry. This union only opens the shell.
permission('open', 'Open the budget page', 'Show City budget in the MDT. Each tab still checks its own permission.', { police = 3, ems = 3, civil = 0, doj = 0 })
permission('view', 'See the city budget', 'See the treasury, weekly totals and budget history.', { civil = 0, doj = 0 })
permission('own', 'See our department', 'See our account, books and requests. Chiefs can ask for money.', { police = 3, ems = 3, doj = 2, civil = 0 })
permission('draft', 'Write budgets', 'Create, change and delete City Hall drafts.', { civil = 1 })
permission('submit', 'Submit budgets', 'Send a City Hall draft to a judge.', { civil = 3 })
permission('decide', 'Give extra money', 'Approve or refuse requests and give money from the treasury.', { civil = 3 })
permission('sign', 'Sign budgets and requests', 'Sign or return budgets and decide larger payments.', { doj = 2 })
permission('books', 'Read account books', 'City Hall sees the treasury. Judges see all accounts.', { civil = 1, doj = 2 })
permission('freeze', 'Issue court orders', 'Freeze a department account or lift the order.', { doj = 2 })

-- A department admin has implicit grants for their own department only. A second membership
-- must never turn e.g. an LSPD chief on duty into a judge or a City Hall signatory.
local function allowed(a, action)
    if not mdt.current(a) then return false end
    if action == 'settings' then return a.superadmin end
    if action == 'ask' then return (a.superadmin or a.grade >= (a.job == 'judge' and 2 or 3)) and allowed(a, 'own') end
    if action == 'own' and not jobs[a.job] then return false end
    local perm = 'budget.' .. action
    if not mdt.can(a, perm, nil, silent) then return false end
    if a.superadmin then return true end
    if action == 'sign' or action == 'freeze' then
        if a.job ~= 'judge' or a.grade < 2 then return false end
    elseif action == 'view' or action == 'books' then
        if a.job ~= 'cityhall' and a.job ~= 'judge' then return false end
    elseif action ~= 'own' and (a.job ~= 'cityhall' or a.grade < (action == 'draft' and 1 or 3)) then return false end
    for _, id in ipairs(mdt.granting(a, perm)) do
        local membership = a.memberships[id]
        if membership and membership.active and membership.viaJob then return true end
    end
    return false
end

local function rights(a)
    local out = {}
    for _, action in ipairs({ 'view', 'own', 'draft', 'submit', 'decide', 'sign', 'books', 'freeze', 'settings', 'ask' }) do
        out[action] = allowed(a, action)
    end
    out.allRequests = out.decide or out.sign or (out.view and a.job == 'cityhall')
    return out
end

local function canRead(a, job)
    if job == a.job and allowed(a, 'own') then return true end
    return (job == 'city' or jobs[job] and (a.job == 'judge' or a.superadmin)) and allowed(a, 'books')
end

local function city(method, ...)
    if GetResourceState('blue_city') ~= 'started' then return nil, offline end
    local ok, answer = pcall(function(...)
        local resource = exports.blue_city
        return resource[method](resource, ...)
    end, ...)
    if not ok or type(answer) ~= 'table' then return nil, offline end
    if answer.ok ~= true then return nil, type(answer.error) == 'string' and answer.error or offline end
    if answer.data == nil then return true end
    return answer.data
end

local function write(a, action, method, details, ...)
    if not allowed(a, action) or not mdt.current(a) then return nil, 'no_permission' end
    local by = { citizenid = a.citizenid, name = a.name, job = a.job, grade = a.grade, admin = a.superadmin }
    local result, err = city(method, by, ...)
    mdt.audit.log(a, { action = 'budget.' .. method:sub(5), result = err == nil, details = details })
    if err then return nil, err end
    if not mdt.current(a) then return nil, 'session_changed' end
    if type(result) == 'table' then
        result.by, result.signedBy, result.decidedBy = nil, nil, nil
    end
    return result
end

local function integer(x, min, max)
    if type(x) == 'number' then return v.int(x, min, max) end
end

local function text(value, max, allowEmpty)
    if type(value) ~= 'string' or #value > max * 4 or (utf8.len(value) or max + 1) > max then return nil end
    return v.text(value, max, allowEmpty)
end

local function numbers(input, keys, limit)
    if type(input) ~= 'table' then return end
    local out = {}
    for key in pairs(input) do if not keys[key] then return end end
    for key in pairs(keys) do
        out[key] = integer(input[key], 0, limit)
        if not out[key] then return end
    end
    return out
end

local function page(data)
    local p, size = integer(data.page or 1, 1, 100000), integer(data.perPage or 20, 1, 50)
    if p and size then return { page = p, perPage = size } end
end

-- Display summaries are prepared on the server from the same snapshot as the rows.
-- No client-supplied total, balance, actor, threshold or target account authorises a payment.
local function total(rows)
    local n = 0
    for _, value in pairs(rows or {}) do n = n + value end
    return n
end

local function bars(rows)
    local largest, list = 0, {}
    for key, amount in pairs(rows or {}) do
        if amount > 0 then
            largest = math.max(largest, amount)
            list[#list + 1] = { key = key, amount = amount }
        end
    end
    table.sort(list, function(x, y) return x.amount > y.amount or x.amount == y.amount and x.key < y.key end)
    for _, row in ipairs(list) do row.width = 100 * row.amount / largest end
    return list
end

local function comparison(income, out)
    return { income = income, out = out, margin = math.abs(income - out),
        result = income == out and 'Balanced' or income > out and 'Surplus' or 'Shortfall' }
end

local function summary(data)
    local week = data.week or {}
    local result = comparison(total(week.income), total(week.out))
    result.incoming, result.outgoing = bars(week.income), bars(week.out)
    result.treasury, result.enabled = data.treasury, data.enabled
    result.rates, result.halves = data.rates, data.halves
    result.departments = {}
    for _, d in ipairs(data.departments or {}) do
        result.departments[#result.departments + 1] = { job = d.job, label = d.label, weekly = d.weekly }
    end
    local budget = data.budget
    if type(budget) == 'table' then
        result.number, result.auto = budget.number, budget.auto
        result.rates, result.halves = result.rates or budget.rates, result.halves or budget.halves
        result.plan = comparison(result.income, total(budget.lines))
    end
    return result
end

local function sameMap(left, right)
    if type(left) ~= 'table' or type(right) ~= 'table' then return false end
    for key, value in pairs(left) do if value ~= right[key] then return false end end
    for key in pairs(right) do if left[key] == nil then return false end end
    return true
end

local function sameBudget(row, previous)
    return type(previous) == 'table' and previous.state == row.state and (row.note or '') == (previous.note or '')
        and sameMap(row.lines, previous.lines) and sameMap(row.rates, previous.rates) and sameMap(row.halves, previous.halves)
end

local function describe(row, a, income)
    row.weekly = total(row.lines)
    if row.state == 'draft' or row.state == 'waiting' then row.plan = comparison(income, row.weekly) end
    row.mine = row.by == a.citizenid
    row.by, row.signedBy = nil, nil
    return row
end

mdt.callback('budget.public', { public = true, read = true, reason = 'Only published totals and rates from CityPublic, with no names, reasons or private balances.' }, function(_, data)
    if next(data) then return nil, 'bad_request' end
    local result, err = city('CityPublic')
    if not result then return nil, err end
    return summary(result)
end)

mdt.callback('budget.home', { custom = true, read = true, reason = 'Return only the tabs, account list and figures authorised for this active job.' }, function(a)
    local r = rights(a)
    if not (r.view or r.own or r.books or r.freeze or r.decide or r.settings) then return nil, 'no_permission' end
    local home = { rights = r, job = a.job, accounts = {}, departments = {} }
    if r.view or r.freeze or r.decide or r.books then
        local data, err = city('CityOverview')
        if not data then return nil, err end
        home.enabled = data.enabled
        if r.view then
            home.overview = summary(data)
            home.active = data.budget and describe(data.budget, a, home.overview.income)
            home.waiting = data.waiting and describe(data.waiting, a, home.overview.income)
            if r.allRequests then home.requestsOpen = data.requestsOpen end
        end
        if canRead(a, 'city') then home.accounts[1] = { value = 'city', label = 'City treasury' } end
        for _, dept in ipairs(data.departments or {}) do
            home.departments[#home.departments + 1] = (r.view or r.freeze) and dept or { job = dept.job, label = dept.label }
            if canRead(a, dept.job) then home.accounts[#home.accounts + 1] = { value = dept.job, label = dept.label } end
        end
    else
        if GetResourceState('blue_city') ~= 'started' then return nil, offline end
        home.accounts[1] = { value = a.job, label = jobs[a.job] }
    end
    local settings, err = city('CitySettings')
    if not settings then return nil, err end
    home.enabled, home.judgeLimit = settings.enabled, settings.judgeLimit
    if r.view then home.maxRate, home.autoHours = settings.maxRate, settings.autoHours end
    if r.settings then home.settings = settings end
    if not mdt.current(a) then return nil, 'session_changed' end
    return home
end)

mdt.callback('budget.department', { perm = 'budget.own', read = true }, function(a, data)
    if not allowed(a, 'own') or data.job and data.job ~= a.job then return nil, 'no_permission' end
    local dept, err = city('CityDepartment', a.job)
    if not dept then return nil, err end
    if dept.job ~= a.job or not allowed(a, 'own') then return nil, 'no_permission' end
    dept.spending = bars(dept.spent7)
    for _, request in ipairs(dept.requests or {}) do request.by = nil end
    return dept
end)

-- An open page refreshes itself. One audit row per account and ten minutes, not one per refresh.
local audited = {}
mdt.callback('budget.books', { read = true, custom = true, reason = 'Only own books, City Hall treasury or a judge with account access.' }, function(a, data)
    local query = page(data)
    if not query or type(data.job) ~= 'string' then return nil, 'bad_request' end
    if not canRead(a, data.job) then return nil, 'no_permission' end
    query.job = data.job
    if data.kind ~= nil then
        if type(data.kind) ~= 'string' or #data.kind > 16 or not data.kind:match('^[a-z_]+$') then return nil, 'bad_request' end
        query.kind = data.kind
    end
    for _, key in ipairs({ 'from', 'to' }) do
        if data[key] ~= nil then
            query[key] = integer(data[key], 0, 4102444800)
            if not query[key] then return nil, 'bad_request' end
        end
    end
    if query.from and query.to and query.from > query.to then return nil, 'Choose an end date on or after the start date.' end
    local result, err = city('CityBooks', query)
    if not result then return nil, err end
    if not canRead(a, query.job) then return nil, 'no_permission' end
    for _, row in ipairs(result.rows) do if row.account ~= query.job then return nil, 'restricted' end end
    local visit = query.job .. os.time() // 600
    if audited[a.citizenid] ~= visit then
        audited[a.citizenid] = visit
        mdt.audit.log(a, { action = 'budget.books', details = query })
    end
    return result
end)

mdt.callback('budget.budgets', { read = true, perm = 'budget.view' }, function(a, data)
    if not allowed(a, 'view') then return nil, 'no_permission' end
    local query = page(data)
    if not query then return nil, 'bad_request' end
    local result, err = city('CityBudgets', query)
    if not result then return nil, err end
    local overview
    overview, err = city('CityOverview')
    if not overview then return nil, err end
    if not allowed(a, 'view') then return nil, 'no_permission' end
    local income = total(overview.week.income)
    for _, row in ipairs(result.rows) do describe(row, a, income) end
    return result
end)

mdt.callback('budget.preview', { read = true, perm = 'budget.draft' }, function(a, data)
    if not allowed(a, 'draft') or not allowed(a, 'view') then return nil, 'no_permission' end
    local lines = numbers(data.lines, jobs, 5000000)
    if not lines then return nil, 'Enter whole dollars from $0 to $5,000,000 for every department.' end
    local overview, err = city('CityOverview')
    if not overview then return nil, err end
    if not allowed(a, 'view') or not allowed(a, 'draft') then return nil, 'no_permission' end
    return comparison(total(overview.week.income), total(lines))
end)

-- All edits to one draft pass through this lock. Compare the figures the viewer saw, even
-- for two edits within the same Unix second. The city still checks its state atomically.
local function withBudget(a, data, action, fn)
    local id = integer(data.id, 1, 2147483647)
    if not id then return nil, 'bad_request' end
    if not allowed(a, action) or not allowed(a, 'view') then return nil, 'no_permission' end
    return mdt.records.lock('city_budget', id, function()
        local row, err = city('CityBudget', id)
        if not row then return nil, err end
        if not allowed(a, 'view') or not allowed(a, action) then return nil, 'no_permission' end
        if row.state ~= (action == 'sign' and 'waiting' or 'draft') or not sameBudget(row, data.previous) then return nil, changed end
        if action == 'sign' and row.by == a.citizenid then return nil, 'Another judge must review a budget you submitted.' end
        return fn(id)
    end)
end

mdt.callback('budget.saveDraft', { perm = 'budget.draft' }, function(a, data)
    if not allowed(a, 'draft') or not allowed(a, 'view') then return nil, 'no_permission' end
    local draft = { lines = numbers(data.lines, jobs, 5000000), rates = numbers(data.rates, tax, 100),
        halves = numbers(data.halves, shares, 100), note = text(data.note, 500, true) }
    if not draft.lines or not draft.rates or not draft.halves or not draft.note then return nil, 'bad_request' end
    local function save(id)
        draft.id = id
        return write(a, 'draft', 'CitySaveDraft', { id = id, weekly = total(draft.lines) }, draft)
    end
    if data.id ~= nil then return withBudget(a, data, 'draft', save) end
    return save()
end)

mdt.callback('budget.deleteDraft', { perm = 'budget.draft' }, function(a, data)
    return withBudget(a, data, 'draft', function(id) return write(a, 'draft', 'CityDeleteDraft', { id = id }, id) end)
end)

mdt.callback('budget.submit', { perm = 'budget.submit' }, function(a, data)
    return withBudget(a, data, 'submit', function(id) return write(a, 'submit', 'CitySubmit', { id = id }, id) end)
end)

local function answer(data)
    if type(data.agree) ~= 'boolean' then return end
    return text(data.reason or '', 255, data.agree)
end

mdt.callback('budget.sign', { perm = 'budget.sign' }, function(a, data)
    local reason = answer(data)
    if not reason then return nil, 'Give a reason for sending the budget back.' end
    return withBudget(a, data, 'sign', function(id)
        return write(a, 'sign', 'CitySign', { id = id, agree = data.agree }, id, data.agree, reason)
    end)
end)

mdt.callback('budget.requests', { custom = true, read = true, reason = 'Chiefs see their own requests. City Hall and signing judges may review all departments.' }, function(a, data)
    local r = rights(a)
    if not r.allRequests and not r.own then return nil, 'no_permission' end
    local query = page(data)
    if not query or data.state ~= nil and not states[data.state] or data.job ~= nil and not jobs[data.job] then return nil, 'bad_request' end
    query.state, query.job = data.state, data.job
    if not r.allRequests then
        if query.job and query.job ~= a.job then return nil, 'no_permission' end
        query.job = a.job
    end
    local result, err = city('CityRequests', query)
    if not result then return nil, err end
    local live = rights(a)
    if not live.allRequests and not (live.own and query.job == a.job) then return nil, 'no_permission' end
    for _, request in ipairs(result.rows) do
        if query.job and request.job ~= query.job then return nil, 'restricted' end
        request.mine = request.by == a.citizenid
        request.by = nil
    end
    return result
end)

local function transfer(a, data, ask)
    local action = ask and 'ask' or 'decide'
    if not allowed(a, action) then return nil, 'no_permission' end
    if ask and data.job ~= nil and data.job ~= a.job then return nil, 'no_permission' end
    local job = ask and a.job or data.job
    local amount, reason = integer(data.amount, 1, 2147483647), text(data.reason, 255)
    if not jobs[job] or not amount or not reason then return nil, 'bad_request' end
    return write(a, action, ask and 'CityAsk' or 'CityGive', { job = job, amount = amount },
        { job = job, amount = amount, reason = reason })
end

mdt.callback('budget.requestFunds', { perm = 'budget.own' }, function(a, data) return transfer(a, data, true) end)
mdt.callback('budget.transferFunds', { perm = 'budget.decide' }, function(a, data) return transfer(a, data, false) end)

local function decide(a, data, judge)
    local id, reason = integer(data.id, 1, 2147483647), answer(data)
    if not id or not reason then return nil, 'bad_request' end
    -- The amount and recipient are immutable and resolved from this id inside blue_city.
    return write(a, judge and 'sign' or 'decide', judge and 'CitySignRequest' or 'CityDecide',
        { id = id, agree = data.agree }, id, data.agree, reason)
end

mdt.callback('budget.decide', { perm = 'budget.decide' }, function(a, data) return decide(a, data, false) end)
mdt.callback('budget.signRequest', { perm = 'budget.sign' }, function(a, data) return decide(a, data, true) end)

mdt.callback('budget.order', { perm = 'budget.freeze' }, function(a, data)
    local reason = text(data.reason, 255)
    if not jobs[data.job] or type(data.on) ~= 'boolean' or not reason then return nil, 'bad_request' end
    return write(a, 'freeze', 'CityFreeze', { job = data.job, on = data.on }, data.job, data.on, reason)
end)

mdt.callback('budget.saveSettings', { custom = true, reason = 'Only a current MDT super-admin can change state settings.' }, function(a, data)
    if not allowed(a, 'settings') then return nil, 'no_permission' end
    local settings = { enabled = data.enabled, grantWeekly = integer(data.grantWeekly, 0, 2147483647),
        maxRate = integer(data.maxRate, 0, 100), judgeLimit = integer(data.judgeLimit, 0, 2147483647), autoHours = integer(data.autoHours, 1, 8760) }
    if type(settings.enabled) ~= 'boolean' or not settings.grantWeekly or not settings.maxRate or not settings.judgeLimit or not settings.autoHours then
        return nil, 'bad_request'
    end
    return mdt.records.lock('city_budget', 'settings', function()
        local current, err = city('CitySettings')
        if not current then return nil, err end
        if not sameMap(current, data.previous) then return nil, changed end
        return write(a, 'settings', 'CitySaveSettings', settings, settings)
    end)
end)

local function dollars(n)
    local s = tostring(n):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
    return '$' .. s
end

local function unavailable()
    return { value = '—', hint = 'City budget unavailable' }
end

mdt.stats.define('budget.account', { label = 'Department account', order = 70, tone = 'green' })
mdt.stats.provide('budget.account', function(a)
    if not allowed(a, 'own') then return { value = '—', hint = 'No department account' } end
    local dept = city('CityDepartment', a.job)
    if not dept or not allowed(a, 'own') then return unavailable() end
    return { value = dollars(dept.balance), hint = dept.label .. (dept.frozen and ' · Frozen' or '') }
end, 'budget.own')

mdt.stats.define('budget.signature', { label = 'Waiting for your signature', order = 71, tone = 'amber' })
mdt.stats.provide('budget.signature', function(a)
    if not allowed(a, 'sign') then return { value = '—', hint = 'Judges only' } end
    local overview = city('CityOverview')
    local requests = city('CityRequests', { page = 1, perPage = 1, state = 'judge' })
    if not overview or not requests or not allowed(a, 'sign') then return unavailable() end
    local budget = overview.waiting and overview.waiting.by ~= a.citizenid
    return { value = requests.total + (budget and 1 or 0), hint = budget and 'Budget and extra funds' or 'Extra funds' }
end, 'budget.sign')

mdt.stats.define('budget.requests', { label = 'Open requests', order = 72, tone = 'blue' })
mdt.stats.provide('budget.requests', function(a)
    if not allowed(a, 'decide') then return { value = '—', hint = 'City Hall only' } end
    local overview = city('CityOverview')
    if not overview or not allowed(a, 'decide') then return unavailable() end
    return { value = overview.requestsOpen, hint = 'City budget' }
end, 'budget.decide')

-- broadcast() deliberately excludes the civilian portal. push() only reaches open sessions.
-- No account, actor or record identifier is sent to the public.
local function refresh(topic)
    for _, src in ipairs(GetPlayers()) do mdt.push(tonumber(src), 'budget.changed', { topic = topic }) end
end
AddEventHandler('blue_city:server:changed', refresh)
AddEventHandler('onServerResourceStart', function(name) if name == 'blue_city' then refresh('settings') end end)
AddEventHandler('onResourceStop', function(name) if name == 'blue_city' then refresh('settings') end end)

AddEventHandler('blue_city:server:notice', function(n)
    if type(n) ~= 'table' or not jobs[n.to] or not integer(n.minGrade, 0, 1000) or type(n.title) ~= 'string' then return end
    local ids = mdt.directory.forJob(n.to)
    local members, err = mdt.members.of(ids)
    if err == 'stale' then members, err = mdt.members.of(ids) end
    if err then return end
    for cid, member in pairs(members) do
        for _, role in ipairs(member.memberships) do
            if role.job == n.to and role.grade >= n.minGrade then
                local src = mdt.sourceOf(cid)
                local a = src and mdt.actor(src)
                if not src or a and a.job == n.to and a.grade >= n.minGrade and (allowed(a, 'view') or allowed(a, 'own')) then
                    mdt.notify.send(cid, { kind = 'budget', title = n.title, body = n.text, link = n.page })
                end
                break
            end
        end
    end
end)
