export default { pages: [
    { id: 'dispatch', title: 'Dispatch', icon: 'radio', permission: 'calls.view', nav: { section: 'Dispatch', order: 50 }, load: () => import('./Dispatch.svelte') },
] }
