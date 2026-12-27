

export default {
    pages: [
        {
            id: 'roster',
            single: true,
            title: 'Roster',
            icon: 'users',
            load: () => import('./Roster.svelte'),
            permission: 'roster.view',
            nav: { section: 'Department', order: 300 },
        },
        {
            id: 'guide',
            single: true,
            title: 'Department guide',
            icon: 'book',
            load: () => import('./Guide.svelte'),
            permission: 'roster.view',
            nav: { section: 'Department', order: 307 },
        },
    ],
}
