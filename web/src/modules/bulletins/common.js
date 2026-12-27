// Shared by the bulletin and SOP pages: categories, error texts and date helpers.
import { call, errorText } from '$lib/api.js'
import { session } from '$lib/session.svelte.js'

const TEXTS = {
    bad_expiry: 'Pick an expiry date within the next year.',
    empty_sop: 'Write the draft before releasing it.',
    version_changed: 'A newer version was released meanwhile. Reload and try again.',
}

export const explain = (err) => TEXTS[err?.code ?? err] ?? errorText(err)

// Board and SOP metadata are separate calls: the SOP pages need only sops.view, the board bulletins.view.
// Each is cached until the session or the policy changes (a role or grant change can change both answers).
const cache = new Map()
const stamp = () => `${session.generation}:${session.policyGeneration}`

function cached(name, force) {
    const hit = cache.get(name)
    if (hit && !force && hit.stamp === stamp()) return hit.promise
    const entry = { stamp: stamp(), promise: null }
    entry.promise = call(name).catch((err) => {
        if (cache.get(name) === entry) cache.delete(name)
        throw err
    })
    cache.set(name, entry)
    return entry.promise
}

/** Bulletin categories, and the departments the viewer may post and pin in. */
export const loadMeta = (force = false) => cached('bulletins.meta', force)

/** SOP categories, and the departments the viewer may write SOPs in. */
export const loadSopMeta = (force = false) => cached('bulletins.sops.meta', force)

export const labelOf = (list, value) => list?.find((c) => c.value === value)?.label ?? value

/** yyyy-mm-dd for a date input, from unix seconds. */
export function dateInput(seconds) {
    if (!seconds) return ''
    const d = new Date(seconds * 1000)
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

/** Unix seconds at the end of a yyyy-mm-dd day, or false for no expiry. */
export const fromDateInput = (value) => (value ? Math.floor(new Date(`${value}T23:59:00`).getTime() / 1000) : false)
