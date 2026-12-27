// The permission matrix's rules on the client, so a pending change shows its effect before it is saved.
// The server decides; this mirrors its inheritance (modules/management/model.lua, effective()).

/** own: { perm: true|false }. Returns { roleId: { perm: true|false } }. */
export function effective(roles, everyone = {}) {
    const list = [...roles].sort((a, b) => a.rank - b.rank || a.id - b.id)
    const out = {}
    let below = { ...everyone }

    for (let i = 0; i < list.length; ) {
        const rank = list[i].rank
        const level = {}
        let j = i
        for (; j < list.length && list[j].rank === rank; j++) {
            const role = list[j]
            const eff = { ...below }
            for (const [perm, effect] of Object.entries(role.own)) if (eff[perm] !== false) eff[perm] = effect
            out[role.id] = eff
            for (const [perm, effect] of Object.entries(role.own)) if (level[perm] === undefined || effect === false) level[perm] = effect
        }
        const next = { ...below }
        for (const [perm, effect] of Object.entries(level)) if (next[perm] !== false) next[perm] = effect
        below = next
        i = j
    }

    return out
}

/** 'grant' | 'deny' | 'inherit' for an own value. */
export const effectOf = (value) => (value === true ? 'grant' : value === false ? 'deny' : 'inherit')
export const valueOf = (effect) => (effect === 'grant' ? true : effect === 'deny' ? false : undefined)

export const recordGroups = {
    report: { name: 'Reports', module: 'records', kinds: {
        incident: 'Incident', arrest: 'Arrest', traffic: 'Traffic', use_of_force: 'Use of force', investigation: 'Investigation', other: 'Other',
    } },
    sop: { name: 'SOPs', module: 'bulletins', kinds: {
        general: 'General', patrol: 'Patrol', traffic: 'Traffic', force: 'Use of force', custody: 'Custody',
        investigations: 'Investigations', court: 'Court', medical: 'Medical', administration: 'Administration',
    } },
    bulletin: { name: 'Bulletins', module: 'bulletins', kinds: {
        general: 'General', announcement: 'Announcement', operations: 'Operations', training: 'Training', event: 'Event', recruitment: 'Recruitment',
    } },
}
export const limitNames = { edit: 'View and edit', view: 'View only', hidden: 'Hidden' }
export const categoryKey = (type, category) => type + '.' + category

export function categoryAllows(rule, roles, edit) {
    if (!rule || roles.some(r => r.admin)) return true
    const assigned = roles.map(r => rule.roles['r' + r.id]).filter(Boolean)
    const value = assigned.length ? assigned : [rule.default]
    return !value.includes('hidden') && (!edit || !value.includes('view'))
}

/** Permissions grouped by category, in registration order, filtered by a search string. */
export function groups(permissions, query) {
    const q = query.trim().toLowerCase()
    const out = new Map()
    for (const perm of permissions) {
        const text = `${perm.name} ${perm.label ?? ''} ${perm.description ?? ''} ${perm.category ?? ''}`.toLowerCase()
        if (q && !text.includes(q)) continue
        const name = perm.category ?? perm.module ?? 'Other'
        if (!out.has(name)) out.set(name, [])
        out.get(name).push(perm)
    }
    return [...out].map(([name, perms]) => ({ name, perms }))
}
