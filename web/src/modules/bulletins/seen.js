import { call, emitPush } from '$lib/api.js'
import { router } from '$lib/router.svelte.js'
import { can, session } from '$lib/session.svelte.js'

// Restoring a hidden tab never marks a bulletin or a released SOP as read.
export function readingReceipt(key, type, id, marker) {
    if (!marker || router.active !== key || !session.modules.includes('dashboard') || !can('dashboard.view')) return
    const generation = session.generation
    const timer = setTimeout(async () => {
        if (!session.open || generation !== session.generation || router.active !== key) return
        try {
            await call('dashboard.seen', { type, id, marker })
            if (session.generation === generation) emitPush('dashboard.refresh')
        } catch { /* A refused receipt leaves the item unread. */ }
    }, 750)
    return () => clearTimeout(timer)
}
