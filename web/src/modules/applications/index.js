// Made with AI. Links from search are consumed once, keeping application IDs out of saved tab layouts.
const load = () => import('./Applications.svelte')

export default {
    pages: [
        { id: 'applications', title: 'Applications', icon: 'file', permission: 'applications.view', single: true,
            load, nav: { section: 'Department', order: 318 } },
        { id: 'applicationsPublic', title: 'Applications', icon: 'file', mode: 'public', single: true,
            load, nav: { section: 'General', order: 105 } },
    ],
}
