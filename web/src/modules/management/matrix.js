// The server decides. Each role starts with Everyone, regardless of priority or list order.
export function effective(roles, everyone = {}) {
    return Object.fromEntries(roles.map(r => [r.id, { ...everyone, ...r.own }]))
}

// Combine only roles held by this member. An explicit denial also blocks administrator defaults.
export function memberPermissions(roles, everyone = {}, names) {
    const out = new Set()
    const admin = roles.some(r => r.admin)
    for (const name of names) {
        if (roles.some(r => r.own?.[name] === false)) continue
        if (admin || everyone[name] === true || roles.some(r => r.own?.[name] === true)) out.add(name)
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
