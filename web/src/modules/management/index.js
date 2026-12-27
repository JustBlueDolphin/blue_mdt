export default {
    pages: [
        {
            id: 'management',
            title: 'Management',
            single: true,
            icon: 'shield',
            load: () => import('./Management.svelte'),
            permission: 'management.view',
            nav: { section: 'Department', order: 330 },
        },
        {
            id: 'permissions',
            title: 'Permissions',
            single: true,
            icon: 'lock',
            permission: 'management.view',
            nav: { section: 'Department', order: 331 },
            load: () => import('./Permissions.svelte'),
        },
    ],
}
