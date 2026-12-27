import { website } from '$lib/browser.js'

// Records: incident reports, cases and evidence. Record pages open from lists, chips and links.
export default {
    pages: [
        { id: 'reports', title: 'Reports', single: true, icon: 'file', load: () => import('./Reports.svelte'), permission: 'reports.view', nav: { section: 'Records', order: 110 } },
        { id: 'cases', title: 'Cases', icon: 'folder', load: () => import('./Cases.svelte'), permission: 'cases.view', nav: { section: 'Records', order: 120 } },
        { id: 'evidence', title: 'Evidence', icon: 'box', load: () => import('./Evidence.svelte'), permission: 'evidence.view', nav: { section: 'Records', order: 130 } },
        { id: 'dispatch-call', title: 'Dispatch call', icon: 'file', load: () => import('./DispatchCall.svelte'), permission: 'reports.view', available: () => !website, tabTitle: (p) => `Call #${p.id}` },
        { id: 'report-new', title: 'New report', icon: 'file', load: () => import('./NewReport.svelte'), permission: 'reports.create' },
        { id: 'report', title: 'Report', icon: 'file', load: () => import('./Report.svelte'), permission: 'reports.view', tabTitle: () => 'Report' },
        { id: 'case', title: 'Case', icon: 'folder', load: () => import('./Case.svelte'), permission: 'cases.view', tabTitle: () => 'Case' },
        { id: 'evidence_item', title: 'Evidence', icon: 'box', load: () => import('./EvidenceItem.svelte'), permission: 'evidence.view', tabTitle: () => 'Evidence' },
    ],
}
