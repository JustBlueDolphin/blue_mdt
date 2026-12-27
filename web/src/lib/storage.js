// The tablet keeps its existing local recovery journal. A website uses only
// the current tab so closing it or signing out leaves no persistent drafts.
import { website } from './browser.js'

const prefix = 'blue_mdt.web.'
let active = !website

export function clearBrowserStorage() {
    if (!website) return
    active = false
    try {
        // Storage may reorder the remaining keys after every removal.
        const keys = Array.from({ length: sessionStorage.length }, (_, i) => sessionStorage.key(i))
        for (const key of keys) if (key?.startsWith(prefix)) sessionStorage.removeItem(key)
    } catch { /* Browser storage can be disabled. */ }
}

export function openBrowserStorage(citizenid) {
    if (!website) return
    try {
        if (sessionStorage.getItem(prefix + 'owner') !== citizenid) clearBrowserStorage()
        sessionStorage.setItem(prefix + 'owner', citizenid)
    } catch { /* In-memory recovery remains available. */ }
    active = true
}

export const storage = {
    getItem(key) {
        if (!website) return localStorage.getItem(key)
        return active ? sessionStorage.getItem(prefix + key) : null
    },
    setItem(key, value) {
        if (!website) localStorage.setItem(key, value)
        else if (active) sessionStorage.setItem(prefix + key, value)
    },
    removeItem(key) {
        if (!website) localStorage.removeItem(key)
        else if (active) sessionStorage.removeItem(prefix + key)
    },
}
