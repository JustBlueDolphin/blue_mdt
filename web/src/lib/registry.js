// The page registry. Every web/src/modules/<name>/index.js is picked up here at build time; nothing to edit.
// A module's pages only show when the server loaded that module (config/modules.lua) and the viewer holds
// the page's permission. See docs/MODULES.md.
import { can, session } from './session.svelte.js'

/**
 * @typedef {object} MdtPage
 * @property {string} id unique page id, used in links: open('roster') / { page: 'roster', params }
 * @property {string} title tab and nav label
 * @property {boolean} [single] reuse one tab and deliver new link parameters to it
 * @property {{ page: string, params: object }} [shortcut] menu link to part of an existing page
 * @property {string} [icon] Icon name
 * @property {any} component Svelte component; gets { params, tab } props
 * @property {[string,string,string?]} [create] action title, permission and optional button text for N
 * @property {string} [permission] hide the page without it
 * @property {() => boolean} [available] additional session requirements such as an on-duty job
 * @property {{ section: string, order: number }} [nav] show in the left nav
 * @property {'mdt'|'public'|'both'} [mode] where it shows; default 'mdt'
 * @property {(params: object) => string} [tabTitle] title for a tab opened with params
 * @property {(params: object) => object} [normalize] canonical params, so aliases of one record share a tab
 */

const found = import.meta.glob('../modules/*/index.js', { eager: true, import: 'default' })

/** @type {Map<string, MdtPage & { module: string }>} */
const pages = new Map()

for (const [path, def] of Object.entries(found)) {
    const module = path.split('/').at(-2)
    for (const page of def?.pages ?? []) {
        if (pages.has(page.id)) console.error(`[blue_mdt] page ${page.id} is registered twice (${module})`)
        pages.set(page.id, { mode: 'mdt', ...page, module })
    }
}

const fits = (page, mode) => page.mode === 'both' || page.mode === (mode ?? 'mdt')

/** A page the viewer may open now, or undefined. */
export function getPage(id) {
    const page = pages.get(id)
    if (!page || !session.modules.includes(page.module) || !fits(page, session.mode) || !can(page.permission) || (page.available && !page.available())) return undefined
    return page
}

/** Nav sections for the viewer: [{ section, pages }], in nav order. */
export function navSections() {
    const list = [...pages.values()].filter((p) => p.nav && getPage(p.id)).sort((a, b) => a.nav.order - b.nav.order)
    const sections = []
    for (const page of list) {
        let group = sections.find((s) => s.section === page.nav.section)
        if (!group) sections.push((group = { section: page.nav.section, pages: [] }))
        group.pages.push(page)
    }
    return sections
}

/** The first page the viewer may open, for a fresh start. */
export const homePage = () => navSections()[0]?.pages[0]?.id
