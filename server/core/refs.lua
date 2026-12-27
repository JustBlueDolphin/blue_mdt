-- References: the @ and # chips in documents, the CTRL K search, and "Mentioned in" backlinks.
-- Everything is filtered by can(): a viewer without access gets { restricted = true } and no title.
local records = require 'server.core.records'
local access = require 'server.core.access'

local refs = {}

local MAX_RESOLVE <const> = 100

---@class MdtRefResult
---@field type string
---@field id string
---@field title string
---@field subtitle string?

---Searches every record type with this prefix ('@', '#' or nil for all) that the actor may view.
---@param a MdtActor
---@param prefix '@'|'#'|nil
---@param query string
---@param limit integer
---@return MdtRefResult[]
function refs.search(a, prefix, query, limit)
    local out = {}
    local perType = math.max(3, math.floor(limit / 2))

    for name, def in pairs(records.types()) do
        if def.search and def.prefix and (not prefix or def.prefix == prefix) and access.can(a, def.permission .. '.view', nil, { silent = true }) then
            local ok, found = pcall(def.search, a, query, perType)

            if not ok then
                lib.print.error(('record type %s search failed: %s'):format(name, found))
            elseif found and #found > 0 then
                local ids = {}
                for i = 1, #found do ids[i] = tostring(found[i].id) end

                local envelopes = records.envelopes(name, ids)
                local count = 0

                for i = 1, #found do
                    local env = envelopes[ids[i]]

                    if env and count < perType and access.can(a, def.permission .. '.view', env) then
                        out[#out + 1] = { type = name, id = ids[i], title = found[i].title, subtitle = found[i].subtitle }
                        count = count + 1
                    end
                end
            end
        end
    end

    return out
end

---Titles for a list of references, as the viewer may see them. `a` nil means a public viewer: only
---public records resolve, everything else is left out.
---@param a MdtActor?
---@param list { type: string, id: string }[]
---@return table<string, { title: string?, subtitle: string?, restricted: boolean?, missing: boolean? }> keyed 'type:id'
function refs.resolve(a, list)
    local byType = {}
    local out = {}

    for i = 1, math.min(#list, MAX_RESOLVE) do
        local item = list[i]

        if type(item) == 'table' and type(item.type) == 'string' and records.type(item.type) and (type(item.id) == 'string' or type(item.id) == 'number') then
            local id = tostring(item.id)

            if #id <= 64 then
                byType[item.type] = byType[item.type] or {}
                table.insert(byType[item.type], id)
            end
        end
    end

    for name, ids in pairs(byType) do
        local def = records.type(name) --[[@as MdtRecordType]]
        local visible = {}

        if a then
            local envelopes = records.envelopes(name, ids)

            for _, id in ipairs(ids) do
                local env = envelopes[id]

                if env and access.can(a, def.permission .. '.view', env) then
                    visible[#visible + 1] = id
                else
                    out[name .. ':' .. id] = { restricted = true }
                end
            end
        else
            local public = access.publicIds(name, ids)
            for _, id in ipairs(ids) do
                if public[id] then visible[#visible + 1] = id end
            end
        end

        local info = records.info(name, visible, a == nil)
        -- info may await: recheck every id after it (a read callback also rebuilds on any later change).
        local still = not a and access.publicIds(name, visible)

        for _, id in ipairs(visible) do
            -- A record that stopped being public is left out, as if it never was.
            if not still or still[id] then
                local entry = info[id]
                if a and not access.can(a, def.permission .. '.view', { type = name, id = id }) then entry = nil end
                out[name .. ':' .. id] = entry and { title = entry.title, subtitle = entry.subtitle } or { missing = true }
            end
        end
    end

    return out
end

---Documents that mention a record, filtered to the ones the viewer may open.
---@param a MdtActor
---@param targetType string
---@param targetId string
---@param docs table the docs module (passed in to avoid a require cycle)
---@return { docType: string, recordType: string, recordId: string, title: string? }[]
function refs.backlinks(a, targetType, targetId, docs)
    local rows = MySQL.query.await('SELECT doc_type, record_id FROM blue_mdt_mentions WHERE target_type = ? AND target_id = ? LIMIT 200', { targetType, targetId }) or {}
    local list, meta = {}, {}

    for _, row in ipairs(rows) do
        local doc = docs.type(row.doc_type)

        if doc and docs.canRead(a, doc, row.record_id) then
            list[#list + 1] = { type = doc.record, id = row.record_id }
            meta[#meta + 1] = { docType = row.doc_type, docLabel = doc.label, recordType = doc.record, recordId = row.record_id }
        end
    end

    local resolved = refs.resolve(a, list)
    local out = {}

    for _, item in ipairs(meta) do
        local entry = resolved[item.recordType .. ':' .. item.recordId]

        -- Recheck each source document after resolve's SQL awaits.
        local doc = docs.type(item.docType)
        if entry and not entry.restricted and not entry.missing and doc and docs.canRead(a, doc, item.recordId, { silent = true }) then
            item.title = entry.title
            item.subtitle = entry.subtitle
            out[#out + 1] = item
        end
    end

    return out
end

return refs
