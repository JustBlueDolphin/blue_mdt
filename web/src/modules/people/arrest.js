import { session } from '$lib/session.svelte.js'
import { call } from './api.js'

// Creation, copying the charges and serving the warrant are separate writes. Once
// a draft exists, a retry must leave any edits the officer made to it intact.
const drafts = new Map()
let generation

export function arrestDraft(warrant) {
    if (generation !== session.generation) {
        drafts.clear()
        generation = session.generation
    }
    return drafts.get(warrant)?.id
}

export function arrestOnWarrant(record) {
    const { id: warrant, title, citizenid, charges } = record
    if (arrestDraft(warrant)) return
    const existing = drafts.get(warrant)
    if (existing) return existing.saving
    const entry = {}
    drafts.set(warrant, entry)
    const current = () => generation === session.generation && drafts.get(warrant) === entry
    entry.saving = (async () => {
        try {
            const { id } = await call('records.reports.create', {
                title: `Arrest on warrant: ${title}`.slice(0, 160), kind: 'arrest', occurred: Math.floor(Date.now() / 1000),
                subject: { type: 'person', id: citizenid, role: 'suspect' },
            })
            if (!current()) return
            entry.id = id
            await call('records.reports.charges', { id, charges: charges.map(c => ({ citizenid, chargeId: c.id, count: c.count || 1 })) })
            if (current()) await call('people.resolveWarrant', { id: warrant, status: 'served' })
        } finally {
            if (current() && !entry.id) drafts.delete(warrant)
        }
    })()
    return entry.saving
}
