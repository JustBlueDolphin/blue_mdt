-- References: the @ and # chips in documents, the CTRL K search, and "Mentioned in" backlinks.
-- Everything is filtered by can(): a viewer without access gets { restricted = true } and no title.
local records = require 'server.core.records'
local access = require 'server.core.access'
local policy = require 'server.core.policy'
local validate = require 'server.core.validate'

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

-- Group the sources for I/O, retaining their original order for display. Several
-- document fields on one record share an envelope and title, but not necessarily
-- the permission to read that field.
local function sourceBatch(a, docs, rows)
    local groups, sources, seen = {}, {}, {}
    for _, row in ipairs(rows) do
        local doc, id = docs.type(row.doc_type), tostring(row.record_id)
        local key = row.doc_type .. ':' .. id
        if doc and not seen[key] then
            seen[key] = true
            local group = groups[doc.record] or { ids = {}, records = {} }
            groups[doc.record] = group
            if not group.records[id] then
                group.ids[#group.ids + 1] = id
                group.records[id] = {}
            end
            local source = { doc = doc, id = id }
            sources[#sources + 1] = source
            table.insert(group.records[id], source)
        end
    end

    local stamp = policy.epoch
    for name, group in pairs(groups) do
        local envelopes, err = records.envelopes(name, group.ids)
        if err then return nil, err end
        group.envelopes = envelopes
        local visible = {}
        for _, id in ipairs(group.ids) do
            local env, readable = envelopes[id], false
            for _, source in ipairs(group.records[id]) do
                if env and docs.canRead(a, source.doc, id, nil, env) then
                    source.readable, readable = true, true
                end
            end
            if readable then visible[#visible + 1] = id end
        end
        group.titles = records.info(name, visible)
    end

    -- A policy reload can invalidate all the envelopes at once. Refresh them in
    -- batches before canRead would otherwise fall back to individual lookups.
    if policy.epoch ~= stamp then
        for name, group in pairs(groups) do
            local envelopes, err = records.envelopes(name, group.ids)
            if err then return nil, err end
            group.envelopes = envelopes
        end
    end

    local out = {}
    for _, source in ipairs(sources) do
        local doc, id = source.doc, source.id
        local group = groups[doc.record]
        local info, env = group.titles[id], group.envelopes[id]
        -- Recheck both permissions after every title provider has finished.
        if source.readable and info and env and docs.canRead(a, doc, id, { silent = true }, env) then
            out[#out + 1] = { docType = doc.name, docLabel = doc.label, recordType = doc.record,
                recordId = id, title = info.title, subtitle = info.subtitle }
        end
    end
    return out
end

---One page of readable source documents. The mentions key is unique per target.
---Only a returned source can become a client cursor, even across fully hidden batches.
---@param a MdtActor
---@param targetType string
---@param targetId string
---@param docs table the docs module (passed in to avoid a require cycle)
---@param after { docType: string, recordId: string }?
---@return table[]?, table|string? continuation or error
function refs.backlinks(a, targetType, targetId, docs, after)
    if after ~= nil and (type(after) ~= 'table' or type(after.docType) ~= 'string'
        or #after.docType > 48 or not after.docType:match('^[%w_]+%.[%w_]+$')
        or type(after.recordId) ~= 'string' or not validate.id(after.recordId)) then
        return nil, 'bad_request'
    end

    local out = {}
    while true do
        local sql = 'SELECT doc_type, record_id FROM blue_mdt_mentions WHERE target_type = ? AND target_id = ?'
        local params = { targetType, targetId }
        if after then
            sql = sql .. ' AND (doc_type > ? OR (doc_type = ? AND record_id > ?))'
            params[3], params[4], params[5] = after.docType, after.docType, after.recordId
        end
        params[#params + 1] = MAX_RESOLVE
        local rows = MySQL.query.await(sql .. ' ORDER BY doc_type, record_id LIMIT ?', params)
        if not rows then return nil, 'server_error' end
        local links, err = sourceBatch(a, docs, rows)
        if not links then return nil, err end
        for _, link in ipairs(links) do
            if #out == MAX_RESOLVE then
                local last = out[#out]
                return out, { docType = last.docType, recordId = last.recordId }
            end
            out[#out + 1] = link
        end
        if #rows < MAX_RESOLVE then return out end
        local last = rows[#rows]
        after = { docType = last.doc_type, recordId = last.record_id }
    end
end

return refs
