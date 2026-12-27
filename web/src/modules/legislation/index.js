// Laws and the penal code show in the MDT and in the civilian portal (/law); bills are MDT only.
import { focus } from './focus.svelte.js'

export default {
    pages: [
        { id: 'laws', title: 'Laws', icon: 'book', load: () => import('./Laws.svelte'), mode: 'both', nav: { section: 'Legislation', order: 400 } },
        { id: 'law', title: 'Law', icon: 'book', load: () => import('./Law.svelte'), mode: 'both', tabTitle: () => 'Law' },
        {
            id: 'penal-code', title: 'Penal code', icon: 'gavel', load: () => import('./PenalCode.svelte'), mode: 'both',
            nav: { section: 'Legislation', order: 410 },
            // A charge chip opens the code on that charge; every charge shares the one tab, so the charge
            // travels through `focus` instead of the tab params.
            normalize: (params) => {
                if (params?.charge) focus.charge = String(params.charge)
                return {}
            },
        },
        { id: 'bills', title: 'Bills', icon: 'file', load: () => import('./Bills.svelte'), permission: 'bills.view', nav: { section: 'Legislation', order: 420 } },
        { id: 'bill', title: 'Bill', icon: 'file', load: () => import('./Bill.svelte'), permission: 'bills.view', tabTitle: (p) => `Bill ${p.id ?? ''}` },
    ],
}
