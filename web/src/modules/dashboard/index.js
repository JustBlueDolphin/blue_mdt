

export default {
    pages: [
        {
            id: 'dashboard',
            title: 'Dashboard',
            icon: 'dashboard',
            load: () => import('./Dashboard.svelte'),
            permission: 'dashboard.view',
            nav: { section: 'General', order: 10 },
        },
    ],
}
