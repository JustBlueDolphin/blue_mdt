return function(shared)
    local mdt = shared.mdt
    local validate = shared.validate
    local CURRENT = shared.CURRENT

    -- Record types. Chips titles are batch lookups; access is the foundation's.
    mdt.record('bill', {
        label = 'Bill', permission = 'bills', prefix = '#', icon = 'file', colour = '#b197fc',
        route = { page = 'bill', param = 'id' },
        info = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, title, status FROM blue_mdt_legislation_bills WHERE id IN (?)', { ids }) or {}) do
                out[row.id] = { title = row.title, subtitle = ('Bill %s · %s'):format(row.id, row.status) }
            end
            return out
        end,
        -- A bill is not law: its title never shows on public pages, even when the bill itself is public.
        publicInfo = function() return {} end,
        search = function(_, query, limit)
            local like = validate.like(query)
            local out = {}
            for i, row in ipairs(MySQL.query.await('SELECT id, title, status FROM blue_mdt_legislation_bills WHERE title LIKE ? OR id LIKE ? ORDER BY created_at DESC LIMIT ?', { like, like, limit }) or {}) do
                out[i] = { id = row.id, title = row.title, subtitle = ('Bill · %s'):format(row.status) }
            end
            return out
        end,
    })

    mdt.record('law', {
        label = 'Law', permission = 'laws', prefix = '#', icon = 'book', colour = '#9775fa',
        -- The seeded penal code is ownerless: DOJ departments amend it.
        stewards = { 'doj' },
        route = { page = 'law', param = 'id' },
        info = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, title FROM blue_mdt_legislation_laws WHERE id IN (?)', { ids }) or {}) do
                out[row.id] = { title = row.title, subtitle = 'Law' }
            end
            return out
        end,
        search = function(_, query, limit)
            local out = {}
            for i, row in ipairs(MySQL.query.await('SELECT id, title FROM blue_mdt_legislation_laws WHERE title LIKE ? ORDER BY title LIMIT ?', { validate.like(query), limit }) or {}) do
                out[i] = { id = row.id, title = row.title, subtitle = 'Law' }
            end
            return out
        end,
    })

    -- Charges are public data: a custom envelope (exists -> public), no stored envelopes, no owner. They change
    -- only inside an enactment transaction.
    mdt.record('charge', {
        label = 'Charge', permission = 'laws', prefix = '#', icon = 'gavel', colour = '#ff8787',
        route = { page = 'penal-code', param = 'charge' },
        envelopes = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id FROM blue_mdt_legislation_charges WHERE id IN (?)', { ids }) or {}) do
                out[row.id] = { visibility = 'public' }
            end
            return out
        end,
        info = function(ids)
            local out = {}
            for _, row in ipairs(MySQL.query.await('SELECT id, code, title, class, repealed_at IS NOT NULL AND repealed_at <= NOW() AS gone FROM blue_mdt_legislation_charges WHERE id IN (?)', { ids }) or {}) do
                out[row.id] = { title = ('%s %s'):format(row.code, row.title), subtitle = (row.gone == 1 or row.gone == true) and ('%s · repealed'):format(row.class) or row.class }
            end
            return out
        end,
        search = function(_, query, limit)
            local like = validate.like(query)
            local out = {}
            for i, row in ipairs(MySQL.query.await('SELECT c.id, c.code, c.title, c.class FROM blue_mdt_legislation_charges c WHERE ' .. CURRENT .. ' AND (c.code LIKE ? OR c.title LIKE ?) ORDER BY c.code LIMIT ?', { like, like, limit }) or {}) do
                out[i] = { id = row.id, title = ('%s %s'):format(row.code, row.title), subtitle = row.class }
            end
            return out
        end,
    })

    -- Bill text is written in draft only. Leaving draft (review, vote, withdrawn) makes it read only for everyone.
    mdt.doc('legislation.bill', { label = 'Bill', record = 'bill', view = 'bills.view', edit = 'bills.edit',
        canEdit = function(_, id)
            return MySQL.scalar.await('SELECT status FROM blue_mdt_legislation_bills WHERE id = ?', { id }) == 'draft', 'not_draft'
        end })
end
