import { storage } from './storage.js'
import { website } from './browser.js'
// Never persist record titles. A saved link is resolved under the next session's permissions.
export function recentFirst(recent, ref) {
    return [ref, ...recent.filter(r => r.type !== ref.type || r.id !== ref.id)].slice(0, 10)
}

export function localLayout(key, server) {
    try {
        const disk = JSON.parse(storage.getItem(key))
        if (Array.isArray(disk?.tabs) && (!server?.savedAt || disk.savedAt > server.savedAt)) return disk
    } catch { /* Server layout still works without browser storage. */ }
    return server ?? {}
}

// The browser shares open records with the tablet, but only the in-game UI
// can be docked. Saving a web tab must not reset the in-game preference.
export const docked = layout => !website && layout?.dock === true

export function snapshot(router, savedAt, savedLayout) {
    return {
        savedAt, active: router.active, reading: router.reading,
        dock: website ? savedLayout?.dock === true : router.dock,
        tabs: router.tabs.map(({ page, params, pinned }) => ({ page, params, pinned: !!pinned })),
        recent: router.recent.map(({ type, id }) => ({ type, id })),
    }
}

// One shift per duty session. On a fresh NUI the previous last use is a safe lower bound.
export function shiftStart(cid, now, fresh) {
    const key = 'blue_mdt.shift.' + cid
    try {
        const last = Number(storage.getItem(key))
        const current = !fresh && Number(website ? storage.getItem(key + '.start') : sessionStorage.getItem(key))
        const since = current || last || now - 86400
        if (website) storage.setItem(key + '.start', String(since))
        else sessionStorage.setItem(key, String(since))
        storage.setItem(key, String(now))
        return Math.max(0, Math.min(since, now))
    } catch { return now - 86400 }
}
