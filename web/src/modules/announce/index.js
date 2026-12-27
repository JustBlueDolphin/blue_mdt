export default { pages: [
    { id: 'announce-settings', title: 'Announcements', icon: 'radio', permission: 'announce.manage', nav: { section: 'Department', order: 350 }, load: () => import('./Settings.svelte') },
] }
