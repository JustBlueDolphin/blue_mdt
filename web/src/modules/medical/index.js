import { can, session } from '$lib/session.svelte.js'

// A personal role can be primary. Only a current on-duty job establishes service.
export function medicalRights() {
    const me = session.me
    const job = me?.departments?.find(d => d.primary && d.active && d.onDutyJob && d.id === me.primary)
    const admin = !!me?.superadmin
    const enabled = session.modules.includes('medical')
    const entry = enabled && can('medical.search')
    const clinical = entry && (admin || job?.type === 'ems') && can('medical.view')
    const reader = enabled && (admin || ['police', 'doj'].includes(job?.type)) && can('people.view')
    const records = session.modules.includes('records')
    // A released warning can appear on a citizen's profile without medical search access.
    const profileWarning = reader && can('medical.alert.read')
    const warning = entry && profileWarning
    const orders = entry && reader && records && can('cases.view') && can('medicalorders.view')
    const judge = orders && (admin || job?.type === 'doj')
    return { clinical, legal: warning || orders, warning, profileWarning, records, orders, judge }
}

export default {
    pages: [
        { id: 'medical', title: 'Medical', icon: 'plus', permission: 'medical.search', nav: { section: 'People', order: 230 },
            available: () => {
                const { clinical, legal } = medicalRights()
                return clinical || legal
            },
            load: () => import('./Medical.svelte') },
    ],
}
