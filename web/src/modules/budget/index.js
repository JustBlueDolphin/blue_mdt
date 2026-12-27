import { can, session } from '$lib/session.svelte.js'
import { budgetRights } from './common.js'

const nav = { section: 'City', order: 700 }

function available() {
    if (session.me?.superadmin) return true
    const r = budgetRights(session.me, can)
    return r.view || r.own || r.books || r.freeze || r.decide
}

export default {
    pages: [
        { id: 'budget', title: 'City budget', icon: 'book', nav, permission: 'budget.open', available, load: () => import('./City.svelte') },
        { id: 'portal-budget', title: 'City budget', icon: 'book', nav, mode: 'public', load: () => import('./City.svelte') },
    ],
}
