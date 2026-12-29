// Never persist record titles. A saved link is resolved under the next session's permissions.
export function recentFirst(recent, ref) {
    return [ref, ...recent.filter(r => r.type !== ref.type || r.id !== ref.id)].slice(0, 10)
}

export function localLayout(key, server) {
    try {
        const disk = JSON.parse(localStorage.getItem(key))
        if (Array.isArray(disk?.tabs) && (!server?.savedAt || disk.savedAt > server.savedAt)) return disk
    } catch { /* Server layout still works without browser storage. */ }
    return server ?? {}
}

export const docked = layout => layout?.dock === true

export function snapshot(router, savedAt) {
    return {
        savedAt, active: router.active, reading: router.reading,
        dock: router.dock,
        tabs: router.tabs.map(({ page, params, pinned }) => ({ page, params, pinned: !!pinned })),
        recent: router.recent.map(({ type, id }) => ({ type, id })),
    }
}

// One shift per duty session. On a fresh NUI the previous last use is a safe lower bound.
export function shiftStart(cid, now, fresh) {
    const key = 'blue_mdt.shift.' + cid
    try {
        const last = Number(localStorage.getItem(key))
        const current = !fresh && Number(sessionStorage.getItem(key))
        const since = current || last || now - 86400
        sessionStorage.setItem(key, String(since))
        localStorage.setItem(key, String(now))
        return Math.max(0, Math.min(since, now))
    } catch { return now - 86400 }
}
