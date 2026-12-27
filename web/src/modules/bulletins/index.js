import { session } from '$lib/session.svelte.js'

const onDuty = () => !!session.me?.onduty && session.me.jobOnDuty !== false

export default {
    pages: [
        { id: 'notices', title: 'Notices', icon: 'bell', load: () => import('./Notices.svelte'), permission: 'bulletins.view', available: onDuty, nav: { section: 'Department', order: 335 } },
        { id: 'notice', title: 'Notice', icon: 'bell', load: () => import('./Notice.svelte'), permission: 'bulletins.view', available: onDuty, tabTitle: () => 'Notice' },
        { id: 'bulletins', title: 'Bulletins', icon: 'bell', load: () => import('./Bulletins.svelte'), permission: 'bulletins.view', nav: { section: 'Department', order: 340 } },
        { id: 'bulletin', title: 'Bulletin', icon: 'bell', load: () => import('./Bulletin.svelte'), permission: 'bulletins.view', tabTitle: () => 'Bulletin' },
        { id: 'sops', title: 'SOPs', icon: 'book', load: () => import('./Sops.svelte'), permission: 'sops.view', nav: { section: 'Department', order: 345 } },
        { id: 'sop', title: 'SOP', icon: 'book', load: () => import('./Sop.svelte'), permission: 'sops.view', tabTitle: () => 'SOP' },
    ],
}
