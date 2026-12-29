return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local JUDICIAL = shared.JUDICIAL
    local label = shared.label
    local SILENT = shared.SILENT
    local accessMarks = shared.accessMarks
    local utc = shared.utc

    -- Record types and the document body.
    mdt.record('court_doc', {
        onAccess = accessMarks('court_doc'),
        -- Also guards legacy drafts whose envelope is still marked public.
        publishable = function(ids)
            local allowed = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, status FROM blue_mdt_courts_docs WHERE id IN (?)', { ids }) or {}) do
                if shared.DOC_STATUS[row.status] and row.status ~= 'draft' then allowed[row.id] = true end
            end
            return allowed
        end,
        label = 'Court document', permission = 'court', prefix = '#', icon = 'gavel', colour = '#ffa94d',
        route = { page = 'court-doc', param = 'id' },
        info = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, kind, title FROM blue_mdt_courts_docs WHERE id IN (?)', { ids }) or {}) do
                out[row.id] = { title = row.title, subtitle = ('%s %s'):format(label(row.kind), row.id) }
            end
            return out
        end,
        search = function(_, query, limit)
            local like = validate.like(query)
            local out = {}
            for i, row in ipairs(MySQL.query.await('SELECT id, kind, title FROM blue_mdt_courts_docs WHERE title LIKE ? OR id LIKE ? OR case_no LIKE ? ORDER BY updated_at DESC LIMIT ?', { like, like, like, limit }) or {}) do
                out[i] = { id = row.id, title = row.title, subtitle = ('%s %s'):format(label(row.kind), row.id) }
            end
            return out
        end,
    })

    mdt.record('hearing', {
        onAccess = accessMarks('hearing'),
        label = 'Hearing', permission = 'hearings', prefix = '#', icon = 'clock', colour = '#3bc9db',
        route = { page = 'hearing', param = 'id' },
        info = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, title, UNIX_TIMESTAMP(starts_at) AS startsAt FROM blue_mdt_courts_hearings WHERE id IN (?)', { ids }) or {}) do
                out[row.id] = { title = row.title, subtitle = ('Hearing %s'):format(utc(row.startsAt)) }
            end
            return out
        end,
        search = function(_, query, limit)
            local like = validate.like(query)
            local out = {}
            for i, row in ipairs(MySQL.query.await('SELECT id, title, UNIX_TIMESTAMP(starts_at) AS startsAt FROM blue_mdt_courts_hearings WHERE title LIKE ? OR id LIKE ? OR case_no LIKE ? ORDER BY starts_at DESC LIMIT ?', { like, like, like, limit }) or {}) do
                out[i] = { id = row.id, title = row.title, subtitle = ('Hearing %s'):format(utc(row.startsAt)) }
            end
            return out
        end,
    })

    -- The text of a judicial document (warrant, order, ruling, verdict, sentence), and of any document once it is
    -- filed or ruled on, is written only by a judge: `court.rule` on that document. Others write drafts.
    local function textEditable(a, kind, status, id)
        if not JUDICIAL[kind] and status == 'draft' then return true end
        return (mdt.can(a, 'court.rule', { type = 'court_doc', id = id }, SILENT))
    end

    mdt.doc('courts.body', { label = 'Court document', record = 'court_doc', view = 'court.view', edit = 'court.edit', public = true,
        canEdit = function(a, id)
            local row = MySQL.single.await('SELECT kind, status FROM blue_mdt_courts_docs WHERE id = ?', { id })
            if not row then return false, 'not_found' end
            return textEditable(a, row.kind, row.status, id), 'judicial'
        end })

    shared.textEditable = textEditable
end
