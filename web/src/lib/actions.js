import { getPage } from './registry.js'
import { open, router } from './router.svelte.js'
import { can, session } from './session.svelte.js'
import { toast } from './ui.svelte.js'

// Drive the page's own creation dialog, including its final checks and defaults.
const create = {
    reports: ['New report', 'reports.create'],
    cases: ['New case', 'cases.create'],
    evidence: ['Log evidence', 'evidence.create'],
    bulletins: ['New bulletin', 'bulletins.create'],
    sops: ['New SOP', 'sops.create'],
    bills: ['New bill', 'bills.create'],
    'court-docs': ['File a court document', 'court.create', 'File'],
    'court-calendar': ['New hearing', 'hearings.create', 'Hearing'],
}

export function newAction(id) {
    const page = getPage(id)
    const spec = page?.create ?? create[id]
    if (!page || !spec || !can(spec[1])) return null
    if (id === 'court-calendar' && !session.me?.superadmin && !session.me?.departments?.some(d => d.active && d.type === 'doj')) return null
    return { title: spec[0], button: spec[2] ?? spec[0], page: id }
}

export function startNew(action) {
    if (!action || !open(action.page)) return
    const key = router.active, generation = session.generation
    const root = document.querySelector('.tablet')
    const stop = () => { observer.disconnect(); clearTimeout(timer) }
    const find = () => {
        if (router.active !== key || !session.open || generation !== session.generation || !newAction(action.page)) return stop()
        const page = root.querySelector('[data-mdt-page]:not(.hidden)')
        if (page?.dataset.mdtPage !== action.page) return
        const button = [...page.querySelectorAll('button:not(:disabled)')].find(el =>
            el.getClientRects().length && (el.dataset.mdtNew !== undefined || el.textContent.trim() === action.button))
        if (button) { stop(); button.click() }
    }
    const observer = new MutationObserver(find)
    const timer = setTimeout(() => { stop(); toast('This action is unavailable.', 'error') }, 4000)
    observer.observe(root, { subtree: true, childList: true, attributes: true, attributeFilter: ['class', 'disabled'] })
    queueMicrotask(find)
}
