// References (@ people, # records): batched title lookups and opening a record's page.
import { call } from './api.js'
import { open } from './router.svelte.js'
import { recordType, session } from './session.svelte.js'

const cache = new Map()
let queue = new Map()
let timer
let generation = -1

function flush() {
    const scope = session.generation
    const batch = queue
    queue = new Map()
    timer = null
    const list = [...batch.keys()].map((key) => {
        const at = key.indexOf(':')
        return { type: key.slice(0, at), id: key.slice(at + 1) }
    })
    const name = session.mode === 'public' ? 'refs.publicResolve' : 'refs.resolve'
    call(name, { list })
        .then((result) => {
            for (const [key, resolve] of batch) resolve(scope !== session.generation ? { restricted: true } : result?.[key] ?? { restricted: session.mode === 'public' })
        })
        .catch(() => {
            for (const [key, resolve] of batch) {
                cache.delete(key)
                resolve({ missing: true })
            }
        })
}

/**
 * Title of a reference as this viewer may see it: { title, subtitle } | { restricted } | { missing }.
 * Calls in the same tick go to the server as one batch.
 */
export function resolveRef(type, id) {
    if (generation !== session.generation) { cache.clear(); generation = session.generation }
    const key = `${type}:${id}`
    if (!cache.has(key)) {
        cache.set(key, new Promise((resolve) => queue.set(key, resolve)))
        timer ??= setTimeout(flush, 30)
    }
    return cache.get(key)
}

/** Forget cached titles (after a record was renamed or its access changed). */
export const forgetRefs = () => cache.clear()

/** Opens the page a record type registered as its route. Returns false when there is none. */
export function openRecord(type, id) {
    const route = recordType(type)?.route
    return route ? open(route.page, { [route.param]: id }) : false
}
