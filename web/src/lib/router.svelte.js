// Tabs. Every open page is a tab; opening a page that is already open focuses it. The layout (open tabs) is
// saved per person so the MDT reopens where they left it.
import { drainEditors } from './editorLifecycle.js'
import { toast } from './ui.svelte.js'
import { call } from './api.js'
import { getPage, homePage } from './registry.js'
import { docked, localLayout, recentFirst, snapshot } from './workspace.js'
import { session } from './session.svelte.js'

const MAX_TABS = 12

export const router = $state({
    /** @type {{ key: string, page: string, params: object, title: string, pinned?: boolean }[]} */
    tabs: [],
    active: null,
    recent: [],
    reading: 'Normal',
    dock: false,
    lists: [],
})

const keyOf = (page, params) => `${page}:${JSON.stringify(params ?? {})}`
const pinnedFirst = (a, b) => Number(!!b.pinned) - Number(!!a.pinned)
const pinnedCount = () => router.tabs.filter(t => t.pinned).length
// A page may map aliases to one canonical form (your own officer entry is "My profile"), so one record never
// opens in two tabs that would each hold the same live document.
const canonical = (page, params) => {
    const def = getPage(page)
    return def?.single ? {} : def?.normalize?.(params ?? {}) ?? params ?? {}
}

function titleOf(page, params) {
    const def = getPage(page)
    return def?.tabTitle?.(params) ?? def?.title ?? page
}

// A list keeps its controls, sorting and current server page until this MDT session ends, also without a tab.
const isList = (tab) => getPage(tab.page)?.nav && !Object.keys(tab.params).length &&
    document.querySelector('[data-mdt-page="' + CSS.escape(tab.page) + '"] [data-mdt-list]')

// All tabs in use: put the first list away. Records, forms and pinned tabs stay.
function makeRoom() {
    const i = router.tabs.findIndex((t) => !t.pinned && t.key !== router.active && isList(t))
    if (i < 0) return false
    forget(router.tabs[i].key)
    router.lists.push(...router.tabs.splice(i, 1))
    return true
}

/**
 * Opens a page in a tab (or focuses it when already open).
 * @param {string} page
 * @param {object} [params]
 */
export function open(page, params = {}) {
    const def = getPage(page)
    if (!def) return false
    if (def.shortcut) return open(def.shortcut.page, { ...def.shortcut.params, ...params })
    // A shortcut can select a particular officer or section without opening a second editor.
    // Keep these one-shot links out of the saved workspace, especially personnel identifiers.
    const intent = def.single && params && Object.keys(params).length ? { ...params } : null
    params = canonical(page, params)
    const key = keyOf(page, params)
    if (!router.tabs.some((t) => t.key === key)) {
        if (router.tabs.length >= MAX_TABS && !makeRoom()) { toast('Close a tab before opening another.', 'error'); return false }
        const at = router.tabs.findIndex((t) => t.key === router.active)
        router.tabs.splice(Math.max(at + 1, pinnedCount()), 0, { key, page, params, title: titleOf(page, params) })
    }
    router.lists = router.lists.filter(t => t.key !== key)
    const tab = router.tabs.find(t => t.key === key)
    if (intent) tab.intent = intent
    // A new link to the same tab may target a different local selection.
    tab.openSequence = (tab.openSequence ?? 0) + 1
    activate(key)
    return true
}

// One-shot links and close guards belong to the live tab only. They are never serialized.
export function consumeIntent(key) {
    const tab = router.tabs.find(t => t.key === key)
    const link = tab?.intent
    if (link) tab.intent = null
    return link
}

export function beforeClose(key, guard) {
    const tab = router.tabs.find(t => t.key === key)
    if (!tab) return
    tab.beforeClose = guard
    return () => { if (tab.beforeClose === guard) delete tab.beforeClose }
}

// Closing the tablet unmounts background tabs and parked lists as well.
export async function canExit() {
    for (const tab of [...router.tabs, ...router.lists]) {
        if (tab.beforeClose && !await tab.beforeClose()) return false
    }
    return true
}

export function reference(tab) {
    const def = session.recordTypes.find(t => t.route?.page === tab.page && tab.params?.[t.route.param] != null)
    return def && { type: def.name, id: String(tab.params[def.route.param]) }
}

// Keep visits separate from tab order and the saved list of recent records.
let back = [], forward = [], generation

function resetVisits() {
    generation = session.identity
    back = []
    forward = []
}

function forget(key) {
    back = back.filter(k => k !== key)
    forward = forward.filter(k => k !== key)
}

function show(tab) {
    router.active = tab.key
    const ref = reference(tab)
    if (ref && session.mode === 'mdt') router.recent = recentFirst(router.recent, ref)
    save()
}

export function activate(key) {
    const tab = router.tabs.find(t => t.key === key)
    if (!tab) return
    if (generation !== session.identity) resetVisits()
    if (key !== router.active) {
        if (router.active) back.push(router.active)
        if (back.length > 100) back.shift()
        forward = []
    }
    show(tab)
}

export function navigate(step) {
    if (generation !== session.identity) return resetVisits()
    const from = step < 0 ? back : forward
    const to = step < 0 ? forward : back
    while (from.length) {
        const key = from.pop()
        const tab = router.tabs.find(t => t.key === key)
        if (!tab || key === router.active || !getPage(tab.page)) continue
        if (router.active) to.push(router.active)
        return show(tab)
    }
}

export function tabRange(tab) {
    const count = pinnedCount()
    return tab.pinned ? [0, count - 1] : [count, router.tabs.length - 1]
}

export function moveTab(key, index) {
    const from = router.tabs.findIndex(t => t.key === key)
    if (from < 0) return
    const [first, last] = tabRange(router.tabs[from])
    const to = Math.max(first, Math.min(index, last))
    if (to === from) return
    router.tabs.splice(to, 0, ...router.tabs.splice(from, 1))
    save()
}

export function pin(key = router.active) {
    const tab = router.tabs.find(t => t.key === key)
    if (!tab) return
    tab.pinned = !tab.pinned
    router.tabs.sort(pinnedFirst)
    save()
}

export function reading(size) {
    router.reading = size
    save()
}

export function dock() {
    router.dock = !router.dock
    save()
}

/** Opens a link stored by the server: { page, params }. */
export const openLink = (link) => link && open(link.page, link.params)

export async function close(key = router.active) {
    const tab = router.tabs.find(t => t.key === key)
    if (!tab) return
    if (tab.pinned) return toast('Unpin this tab before closing it.')
    if (tab.beforeClose && !await tab.beforeClose()) return
    // Bounded: a document the server cannot take right now becomes a draft, and the tab still closes.
    if (await drainEditors(key)) toast('Unsent edits were kept as a draft. Reopen the document to restore them.', 'error')
    const i = router.tabs.findIndex((t) => t.key === key)
    if (i < 0 || router.tabs[i] !== tab) return
    if (isList(tab)) router.lists.push(tab)
    forget(key)
    router.tabs.splice(i, 1)
    if (router.active === key) router.active = router.tabs[Math.min(i, router.tabs.length - 1)]?.key ?? null
    if (!router.active) {
        const home = homePage()
        if (home) return open(home)
    }
    save()
}

export function cycle(step) {
    const i = router.tabs.findIndex((t) => t.key === router.active)
    const next = router.tabs[(i + step + router.tabs.length) % router.tabs.length]
    if (next) activate(next.key)
}

/** Pages call this when they know a better title, e.g. the officer's name. `sub` is the tab's second line: "#12 - Arrest". */
export function setTitle(key, title, sub = null) {
    const tab = router.tabs.find((t) => t.key === key)
    if (tab && title) Object.assign(tab, { title, sub })
}

/** The record a tab shows, for History and Access in the rail: { type, id, history, access } or null. */
export function setTools(key, tools) {
    const tab = router.tabs.find((t) => t.key === key)
    if (tab) tab.tools = tools
}

/** Restores the saved layout, dropping pages the viewer can no longer open. */
export function restore(start) {
    clearTimeout(timer)
    pending = null
    const layout = storageKey() ? localLayout(storageKey(), session.layout) : {}
    const saved = Array.isArray(layout.tabs) ? layout.tabs.slice(0, MAX_TABS) : []
    router.lists = []
    router.reading = ['Small', 'Normal', 'Large'].includes(layout.reading) ? layout.reading : 'Normal'
    router.dock = docked(layout)
    router.recent = Array.isArray(layout.recent) ? layout.recent.filter(r => typeof r?.type === 'string' && typeof r.id === 'string').slice(0, 10) : []
    const seen = new Set()
    router.tabs = saved.filter((t) => t && getPage(t.page) && !getPage(t.page).shortcut).map((t) => {
        const params = canonical(t.page, Array.isArray(t.params) ? {} : t.params) // Lua sends {} back as []
        return { page: t.page, pinned: t.pinned === true, params, key: keyOf(t.page, params), title: titleOf(t.page, params) }
    }).filter((t) => !seen.has(t.key) && seen.add(t.key)).sort(pinnedFirst)
    router.active = router.tabs.find((t) => t.key === layout.active)?.key ?? router.tabs[0]?.key ?? null
    if (start?.page) open(start.page, start.params)
    if (!router.active) {
        const home = homePage()
        if (home) open(home)
    }
    resetVisits()
}

const storageKey = () => session.mode === 'mdt' && session.me?.citizenid && 'blue_mdt.layout.' + session.me.citizenid
let timer, pending
function save() {
    const key = storageKey()
    if (!key || !session.me.onduty && !session.me.superadmin) return
    const layout = snapshot(router, Date.now())
    const text = JSON.stringify(layout)
    try { localStorage.setItem(key, text) } catch { /* also sent to the server */ }
    clearTimeout(timer)
    pending = { key, layout: JSON.parse(text) }
    timer = setTimeout(flushLayout, 450)
}

export function flushLayout() {
    clearTimeout(timer)
    const next = pending
    pending = null
    if (!next || next.key !== storageKey()) return
    return call('layout.save', { layout: next.layout }).catch(() => {
        if (next.key === storageKey() && session.open) toast('Could not sync the tab layout.', 'error')
    })
}
