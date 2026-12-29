// Shared by the booking form, standalone sentences and the fictional preview.
// The live server independently prices every line from the active penal code.
export const chargeClasses = { felony: 'Felony', misdemeanor: 'Misdemeanor', infraction: 'Infraction' }
export const roles = { principal: 'Principal', accomplice: 'Accomplice', accessory: 'Accessory' }
export const fields = ['jail', 'fine', 'parole', 'points', 'licencePoints']
// A grant in another department cannot authorize a new warrant or sentence.
// Older sessions and the offline preview only provide department types.
export function canProcess(me, permission) {
    if (me?.superadmin) return true
    if (me?.personActions !== undefined) {
        if (permission) return me.personActions?.[permission] === true
        if (Object.values(me.personActions ?? {}).includes(true)) return true
    }
    return !!me?.departments?.some(d => d.primary && d.active && (d.type === 'police' || d.type === 'doj'))
}

export function warrantRights(me, can) {
    return {
        warrant: can('warrants.create') && canProcess(me, 'warrants.create'),
        askWarrant: can('warrants.request') && canProcess(me, 'warrants.request'),
    }
}

export const messages = {
    terms_changed: 'The terms changed. Reopen the form to review the new totals.',
    terms_unavailable: 'Plea settings could not be read. Ask a supervisor to check them.',
    reduction_conflict: 'Set the reduction to 0 before using a deal, changing a role or adjusting a fine or jail term.',
    reason_required: 'Give a reason for the charge adjustments.',
    bad_adjustment: 'Check the highlighted amounts. Total parole cannot exceed 99,999 months.',
    sentence_limit: 'The original charges exceed the sentence limit. Check the amounts and counts.',
}
export const defaultRules = () => ({
    version: 0, deals: [],
    classes: Object.fromEntries(Object.keys(chargeClasses).map(key => [key, { accomplice: 1, accessory: 1, parole: 0 }])),
})
export const validFactor = n => Number.isFinite(n) && n >= 0 && n <= 1 && n === Math.round(n * 100) / 100
const scale = (value, multiplier) => Math.floor(value * Math.round(multiplier * 100) / 100)
const whole = (n, max) => Number.isInteger(n) && n >= 0 && n <= max
const amounts = () => ({ fine: 0, jail: 0, parole: 0, points: 0, licencePoints: 0 })

export function validateRules(rules) {
    if (!rules || !whole(rules.version, 2147483646) || !Array.isArray(rules.deals) || rules.deals.length > 20 ||
        !rules.classes || typeof rules.classes !== 'object' || Array.isArray(rules.classes)) return 'Check the plea settings.'
    const names = new Set(), ids = new Set()
    for (const deal of rules.deals) {
        if (!deal || typeof deal.id !== 'string' || !/^[\w:.-]{1,64}$/.test(deal.id) || ids.has(deal.id) ||
            typeof deal.enabled !== 'boolean') return 'Check the plea deal list.'
        const name = typeof deal.name === 'string' ? deal.name.trim() : ''
        if (!name || name !== deal.name || [...name].length > 60 || /[\x00-\x1f\x7f]/.test(name)) return 'Give each deal a name of up to 60 characters.'
        if (names.has(name.toLowerCase())) return 'Use a different name for each plea deal.'
        names.add(name.toLowerCase())
        ids.add(deal.id)
        if (!validFactor(deal.time) || !validFactor(deal.fine)) return 'Use multipliers from 0 to 1, with up to two decimal places.'
    }
    for (const [key, factors] of Object.entries(rules.classes)) {
        if (!Object.hasOwn(chargeClasses, key) || !factors || typeof factors !== 'object' || Array.isArray(factors)) return 'Check the charge classes.'
        for (const [field, value] of Object.entries(factors)) {
            if (!['accomplice', 'accessory', 'parole'].includes(field) || !validFactor(value)) return 'Use multipliers from 0 to 1, with up to two decimal places.'
        }
    }
    return null
}

// Adjustments are for a whole row (count included), after its role and
// before the single plea multiplier. A blank adjustment uses the normal rate.
export function preview(lines, rules, dealId = '', reduction = 0, note = '') {
    const deal = rules.deals.find(item => item.id === dealId && item.enabled)
    const totals = amounts(), base = amounts()
    let negotiated = !!deal, edited = false, financial = false, error = null
    const rows = lines.map(charge => {
        const role = charge.role ?? 'principal'
        const cls = rules.classes[charge.class]
        if (!cls || !Object.hasOwn(roles, role)) error = 'bad_request'
        if (role !== 'principal') negotiated = true
        const factor = role === 'principal' ? 1 : cls?.[role] ?? 1
        const { count, code, title } = charge
        const fine = charge.fine * count, jail = charge.jail_months * count
        base.fine += fine
        base.jail += jail
        const line = {
            id: String(charge.id), code, title, class: charge.class, count, role, factor, paroleFactor: cls?.parole ?? 0,
            fine: scale(fine, factor), jail: scale(jail, factor), points: 0, licencePoints: charge.points * count,
        }
        const limits = { fine: line.fine, jail: line.jail, parole: 99999, points: 10000, licencePoints: 10000 }
        const invalid = {}, automatic = {}
        for (const field of fields) {
            if (field === 'parole') line.parole = scale(line.jail, line.paroleFactor)
            automatic[field] = line[field]
            const value = charge.edits?.[field]
            if (value !== undefined && value !== null) {
                if (!whole(value, limits[field])) {
                    invalid[field] = true
                    error = 'bad_adjustment'
                } else line[field] = value
                line.edited = edited = true
                if (field === 'fine' || field === 'jail') financial = true
            }
            totals[field] += line[field]
        }
        return { line, limits, invalid, automatic }
    })
    if (base.fine > 2147483647 || base.jail > 99999) error = 'sentence_limit'
    if (totals.parole > 99999) error = 'bad_adjustment'
    if (dealId && !deal) error = 'terms_changed'
    if (edited && !note.trim()) error ??= 'reason_required'
    if (reduction > 0 && (negotiated || financial)) error = 'reduction_conflict'
    if (!whole(reduction, 50)) error = 'bad_request'
    const before = { fine: totals.fine, jail: totals.jail }
    totals.fine = deal ? scale(before.fine, deal.fine) : Math.floor(before.fine * (100 - reduction) / 100)
    totals.jail = deal ? scale(before.jail, deal.time) : Math.floor(before.jail * (100 - reduction) / 100)
    return { totals, before, rows, deal, negotiated, edited, financial, error }
}

export function negotiationRequest(lines, rules, quote, note) {
    return {
        version: rules.version,
        ...(quote.deal && { deal: quote.deal.id }),
        note: note.trim(),
        lines: lines.map(charge => ({
            id: String(charge.id), role: charge.role ?? 'principal',
            ...Object.fromEntries(fields.filter(key => charge.edits?.[key] != null).map(key => [key, charge.edits[key]])),
        })),
        preview: quote.totals,
    }
}
