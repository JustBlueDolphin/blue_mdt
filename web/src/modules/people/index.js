export default { pages: [
 { id: 'people-settings', title: 'People settings', icon: 'file', permission: 'people.manage', nav: { section: 'People', order: 220 }, load: () => import('./Settings.svelte') },
 { id: 'people', title: 'Citizens', icon: 'user', permission: 'people.view', nav: { section: 'People', order: 200 }, load: () => import('./People.svelte') },
 { id: 'person', title: 'Citizen profile', icon: 'user', permission: 'people.view', load: () => import('./Person.svelte') },
 { id: 'people-warrants', title: 'Warrants', single: true, icon: 'file', permission: 'warrants.view', nav: { section: 'People', order: 210 }, load: () => import('./Warrants.svelte') },
 { id: 'people-warrant', title: 'Warrant', icon: 'file', permission: 'warrants.view', load: () => import('./Warrant.svelte') },
 { id: 'people-sentence', title: 'Sentence', icon: 'file', permission: 'sentences.view', load: () => import('./Sentence.svelte') },
] }
