import { session } from '$lib/session.svelte.js'

export default {
    pages: [
        {
            // Opened with { citizenid } for someone else; without params it is the viewer's own profile.
            id: 'officer',
            title: 'My profile',
            icon: 'badge',
            load: () => import('./Officer.svelte'),
            nav: { section: 'Department', order: 310 },
            tabTitle: (params) => (params?.citizenid ? 'Officer' : 'My profile'),
            // Your own roster entry is My profile: one tab, one notes session.
            normalize: (params) => (params?.citizenid && params.citizenid === session.me?.citizenid ? {} : params),
        },
    ],
}
