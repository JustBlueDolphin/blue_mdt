const types = ['vehicle', 'bolo', 'impound', 'weapon']
const labels = { vehicle: 'Vehicles', bolo: 'BOLOs', impound: 'Impounds', weapon: 'Weapons' }
export default { pages: types.flatMap((type, i) => [
    { id: type + 's', title: labels[type], single: type === 'bolo', icon: ({ vehicle: 'car', bolo: 'alert', impound: 'lock', weapon: 'shield' })[type], permission: type + '.view', nav: { section: 'Vehicles & weapons', order: 250 + i }, load: () => import('./List.svelte') },
    { id: type, title: labels[type], icon: ({ vehicle: 'car', bolo: 'alert', impound: 'lock', weapon: 'shield' })[type], permission: type + '.view', load: () => import('./Detail.svelte') },
]) }
