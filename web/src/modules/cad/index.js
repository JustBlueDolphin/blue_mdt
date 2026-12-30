import { session } from '$lib/session.svelte.js'

export default {
    pages: [{
        id: 'cad', title: 'Live dispatch', icon: 'signal', single: true, permission: 'cad.view',
        nav: { section: 'Dispatch', order: 49 },
        available: () => !!session.me?.dispatch?.liveBoard && !!session.me?.jobOnDuty,
        load: () => import('./Board.svelte'),
    }],
}
