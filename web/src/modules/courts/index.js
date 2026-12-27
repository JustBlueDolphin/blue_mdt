// Court documents and the calendar in the MDT; the public docket and public filings in the civilian portal (/law).
import { can, session } from '$lib/session.svelte.js'

// A court document or hearing chip opens the same page id in both modes: the MDT view for those who may read
// court records, the public view (public records only, checked by the server) in the portal and for everyone else.
const publicView = (permission) => session.mode === 'public' || !can(permission)

export default {
    pages: [
        { id: 'court-docs', title: 'Court documents', icon: 'gavel', load: () => import('./CourtDocs.svelte'), permission: 'court.view', nav: { section: 'Courts', order: 500 } },
        {
            id: 'court-doc', title: 'Court document', icon: 'gavel', mode: 'both', tabTitle: (p) => p.id ?? 'Court document',
            load: () => (publicView('court.view') ? import('./PortalDoc.svelte') : import('./CourtDoc.svelte')),
        },
        { id: 'court-calendar', title: 'Court calendar', icon: 'clock', load: () => import('./Calendar.svelte'), permission: 'hearings.view', nav: { section: 'Courts', order: 510 } },
        {
            id: 'hearing', title: 'Hearing', icon: 'clock', mode: 'both', tabTitle: (p) => p.id ?? 'Hearing',
            load: () => (publicView('hearings.view') ? import('./PortalHearing.svelte') : import('./Hearing.svelte')),
        },
        { id: 'portal-docket', title: 'Court docket', icon: 'clock', load: () => import('./PortalDocket.svelte'), mode: 'public', nav: { section: 'Courts', order: 520 } },
        { id: 'portal-docs', title: 'Court records', icon: 'gavel', load: () => import('./PortalDocs.svelte'), mode: 'public', nav: { section: 'Courts', order: 530 } },
    ],
}
