// Tags, loaded once per opening of the MDT.
import { call } from './api.js'
import { can, session } from './session.svelte.js'

export const tags = $state({ all: [], usable: [], loaded: false })

let loading = null
let generation = -1

export function loadTags(force = false) {
    if (generation === session.generation && loading && !force) return loading
    generation = session.generation
    Object.assign(tags, { all: [], usable: [], loaded: false })
    loading = null
    if (session.mode !== 'mdt' || !can('tags.view')) return Promise.resolve()
    const request = Promise.all([call('tags.list'), call('tags.usable')])
        .then(([all, usable]) => {
            if (request !== loading || generation !== session.generation) return
            tags.all = all ?? []
            tags.usable = usable ?? []
            tags.loaded = true
        })
        .catch(() => { if (request === loading) loading = null })
    loading = request
    return loading
}

export const tagById = (id) => tags.all.find((t) => t.id === id)
