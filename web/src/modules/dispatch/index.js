import { website } from '$lib/browser.js'

export default { pages: [
    { id: 'dispatch', title: 'Dispatch', icon: 'radio', permission: 'calls.view', available: () => !website, nav: { section: 'Dispatch', order: 50 }, load: () => import('./Dispatch.svelte') },
] }
