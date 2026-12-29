// Role-level access only. The server also applies individual denials, record policies and duty rules.
import { effective, effectOf, valueOf } from './matrix.js'

export const labels = { inherit: 'Default', grant: 'Allow', deny: 'Deny' }
const codes = { inherit: 0, grant: 1, deny: 2 }
export const keyOf = (id, permission) => id + '|' + permission
export const recovery = new Set(['management.view', 'permissions.manage'])

export function rulesFor(data) {
    const type = data.department.type
    // The server requires an active police job for pd.* and a non-police job for staff.*.
    // Hiding the other service's switches avoids suggesting those grants would open its files.
    return data.permissions.filter(p => !type || !p.name.startsWith(type === 'police' ? 'staff.' : 'pd.'))
}

function lock(data, role, name) {
    if (!data.canEdit) return 'You have view-only access.'
    if (!role.editable || (!data.superadmin && role.rank >= data.rank)) return 'Protected role. You can edit only roles with lower priority than yours.'
    if (!data.superadmin && !data.held[name]) return 'You need this permission yourself to change it for another role.'
    return ''
}

export function reconcile(data, edits) {
    const roles = new Map(data.roles.map(role => [role.id, role]))
    const names = new Set(rulesFor(data).map(p => p.name))
    const pending = {}
    let removed = 0, resolved = 0, changed = 0
    for (const [key, edit] of Object.entries(edits)) {
        const role = roles.get(edit.role)
        if (!role || !names.has(edit.permission) || lock(data, role, edit.permission)) {
            removed++
            continue
        }
        const current = effectOf(role.own[edit.permission])
        if (current === edit.to) { resolved++; continue }
        const conflict = edit.from !== current || edit.rank !== role.rank || edit.title !== role.name ||
            edit.admin !== !!role.admin || edit.defaultRole !== !!role.defaultRole
        if (conflict) changed++
        pending[key] = { ...edit, conflict, current }
    }
    return { pending, removed, resolved, changed }
}

// This is one role's contribution. An employee's other roles are evaluated when checking that person.
function outcome(role, name, value) {
    const own = effectOf(role.own[name])
    const denied = value === false
    const allowed = value === true || (!!role.admin && !denied)
    const source = own !== 'inherit' ? role.id : value === true ? 'everyone' : undefined
    const reason = source === role.id ? 'Set here'
        : source === 'everyone' ? 'From Everyone'
        : allowed ? 'Administrator default' : 'No rule applies'
    return {
        own, allowed, source, reason,
        state: denied ? 'denied' : allowed ? 'allowed' : 'unset',
        label: denied ? 'Denied' : allowed ? 'Allowed' : 'Not granted',
    }
}

export function previewAccess(data, pending) {
    const permissions = rulesFor(data)
    const base = [...data.roles].sort((a, b) => a.rank - b.rank || a.id - b.id)
    const roles = base.map(role => ({ ...role, own: { ...role.own }, allowed: 0, denied: 0, edited: 0 }))
    const byId = new Map(roles.map(role => [role.id, role]))
    for (const edit of Object.values(pending)) {
        const role = byId.get(edit.role)
        if (!role) continue
        if (edit.to === 'inherit') delete role.own[edit.permission]
        else role.own[edit.permission] = valueOf(edit.to)
    }
    const original = effective(base, data.everyone)
    const preview = effective(roles, data.everyone)
    const cells = {}, counts = {}, edits = [], impacts = [], blockers = []
    for (const permission of permissions) {
        const name = permission.name
        const totals = counts[name] = { allowed: 0, edited: 0, denied: 0, locked: 0 }
        for (const role of roles) {
            const key = keyOf(role.id, name)
            const result = outcome(role, name, preview[role.id][name])
            const before = original[role.id][name]
            const wasAllowed = before === true || (!!role.admin && before !== false)
            const change = pending[key]
            const cell = cells[key] = {
                key, role, permission, ...result, change, lock: lock(data, role, name),
                previous: before === false ? 'Denied' : wasAllowed ? 'Allowed' : 'Not granted',
                changed: wasAllowed !== result.allowed, direct: result.own !== 'inherit',
            }
            if (cell.allowed) { role.allowed++; totals.allowed++ }
            if (cell.state === 'denied') { role.denied++; totals.denied++ }
            if (cell.lock) totals.locked++
            if (change) { edits.push(cell); role.edited++; totals.edited++ }
            if (cell.changed) impacts.push(cell)
            if (change && cell.lock) blockers.push(role.name + ' · ' + cell.lock)
        }
    }
    // Only a transition from a usable administrator role to none is a lockout.
    // The server also checks actual role holders and their other denials.
    const hasAdmin = effects => roles.some(r => r.admin && [...recovery].every(name => effects[r.id][name] !== false))
    const hadAdmin = hasAdmin(original), keepsAdmin = hasAdmin(preview)
    const needsAdmin = !hadAdmin && !keepsAdmin
    if (hadAdmin && !keepsAdmin) {
        blockers.push('Keep at least one administrator who can open Management and edit permissions.')
    }
    const conflicts = edits.filter(c => c.change.conflict).length
    if (conflicts) blockers.push('Resolve the conflicting changes before saving.')
    if (edits.length > data.limit) blockers.push('Save up to ' + data.limit + ' changes at a time.')
    return { permissions, roles, cells, counts, edits, impacts, blockers, conflicts, needsAdmin }
}

export function updateEdit(cell, effect, pending) {
    if (cell.lock || !Object.hasOwn(codes, effect)) return
    const { key, role, permission } = cell
    const from = cell.change?.from ?? cell.own
    if (from === effect) delete pending[key]
    else pending[key] = { role: role.id, rank: role.rank, title: role.name, admin: !!role.admin, defaultRole: !!role.defaultRole,
        permission: permission.name, from, to: effect }
}

export function payload(data, edits) {
    const perms = [], index = new Map(), changes = []
    for (const { role, permission, to } of Object.values(edits)) {
        if (!index.has(permission)) {
            perms.push(permission)
            index.set(permission, perms.length)
        }
        changes.push([index.get(permission), role, codes[to]])
    }
    return { department: data.department.id, revision: data.revision, perms, changes }
}
