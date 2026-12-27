-- Modules contribute candidate ids. Titles come only from the same checked resolver as record chips.
local mdt = require 'server.mdt'
local work, providers = {}, {}
local silent <const> = { silent = true }

function work.provide(module, label, kind, query, action)
    providers[#providers + 1] = { module = module, label = label, kind = kind, query = query, action = action }
end

-- A warrant and its subject have separate access rules. Only return the two profile
-- fields the card needs, and never attach a citizen id or the unfiltered database row.
local function warrantDetails(a, refs)
    local ids, details = {}, {}
    for _, ref in ipairs(refs) do ids[#ids + 1] = ref.id end
    local rows = MySQL.query.await([[
        SELECT w.id, w.citizenid, IF(w.scope IS NULL, 'Arrest', 'Search') AS kind,
            TRIM(CONCAT_WS(' ', JSON_VALUE(p.charinfo,'$.firstname'), JSON_VALUE(p.charinfo,'$.lastname'))) AS name,
            f.photo FROM blue_mdt_people_warrants w LEFT JOIN players p ON p.citizenid=w.citizenid
            LEFT JOIN blue_mdt_people_profiles f ON f.citizenid=p.citizenid WHERE w.id IN (?)
    ]], { ids }) or {}
    for _, row in ipairs(rows) do details[row.id] = { kind = row.kind } end
    if mdt.can(a, 'people.view', nil, silent) then
        for _, row in ipairs(mdt.filter(a, 'people.view', 'person', rows, 'citizenid')) do
            details[row.id].name = mdt.validate.text(row.name, 128)
            details[row.id].photo = row.photo
        end
    end
    return details
end

local function collectGroup(a, p, since)
    if not mdt.loaded(p.module) then return end
    local def = mdt.records.type(p.kind)
    if not def or not def.route then return end
    local view = def.permission .. '.view'
    if not mdt.can(a, view, nil, silent) or (p.action and not mdt.can(a, p.action, nil, silent)) then return end

    local rows = p.query(a, since, view, p.kind, p.action) or {}
    local refs, notes = {}, {}
    for i = 1, math.min(#rows, 12) do
        local id = mdt.validate.id(rows[i].id)
        local ref = { type = p.kind, id = id }
        if id and not notes[id] and (not p.action or mdt.can(a, p.action, ref, silent)) then
            refs[#refs + 1] = ref
            notes[id] = mdt.validate.text(rows[i].note, 64) or ''
            if #refs == 6 then break end
        end
    end
    if #refs == 0 then return end
    local titles = mdt.refs.resolve(a, refs)
    local details = p.kind == 'warrant' and warrantDetails(a, refs) or {}
    local items = {}
    for _, ref in ipairs(refs) do
        local info = titles[p.kind .. ':' .. ref.id]
        if info and info.title and not info.restricted and not info.missing and mdt.can(a, view, ref, silent)
            and (not p.action or mdt.can(a, p.action, ref, silent)) then
            items[#items + 1] = {
                id = ref.id, title = info.title, note = notes[ref.id] ~= '' and notes[ref.id] or info.subtitle,
                warrant = details[ref.id],
            }
        end
    end
    if #items > 0 then return { label = p.label, type = p.kind, items = items } end
end

function work.collect(a, since)
    local groups = {}
    -- Patient identifiers never enter the general reference search or its cache.
    if mdt.loaded('medical') and mdt.can(a, 'medical.icu', nil, silent) then
        local ok, group = pcall(function() return require('modules.medical.icu').work(a) end)
        if ok and group then
            groups[#groups + 1] = group
        elseif not ok then
            lib.print.error('Dashboard ICU summary could not be loaded')
        end
    end
    for _, p in ipairs(providers) do
        local ok, group = pcall(collectGroup, a, p, since)
        if not ok then
            lib.print.error(('Dashboard provider failed: %s / %s'):format(p.module, p.kind))
        elseif group then
            groups[#groups + 1] = group
        end
    end
    if not mdt.can(a, 'dashboard.view', nil, silent) then return nil, 'no_permission' end
    return groups
end

return work
