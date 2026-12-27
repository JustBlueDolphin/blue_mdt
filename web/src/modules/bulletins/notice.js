import { call, emitPush, errorText } from '$lib/api.js'

const messages = {
    bad_expiry: 'Choose an expiry within the next year.',
    bad_role: 'Choose a role in this department.',
    version_changed: 'This notice changed. Review the latest version.',
    notice_closed: 'This notice has expired or was withdrawn.',
    notice_unread: 'Open this version before acknowledging it.',
    notice_unavailable: 'The notice check is unavailable. Try again or close the MDT.',
    notice_required: 'A notice needs your acknowledgement.',
}
export const noticeError = err => messages[err?.code] ?? errorText(err)
export const receiptKey = notice => ({ id: notice.id, version: notice.version })
export const isActive = notice => !notice.expired && !notice.withdrawnAt && !notice.supersededAt

export function statusOf(row) {
    if (row.supersededAt) return { label: 'Earlier version', tone: 'grey' }
    if (row.withdrawnAt) return { label: 'Withdrawn', tone: 'grey' }
    if (row.expired) return { label: 'Expired', tone: 'grey' }
    if (!row.recipient) return { label: 'Managing', tone: 'grey' }
    if (row.acknowledgedAt) return { label: 'Acknowledged', tone: 'green' }
    if (row.blocking) return { label: 'Required', tone: 'amber' }
    return row.readAt ? { label: 'Read', tone: 'grey' } : { label: 'Unread', tone: 'blue' }
}

// Refresh only the caller's lists. Other viewers receive scoped invalidations from the server.
export async function markNotice(name, notice) {
    const result = await call('bulletins.notices.' + name, receiptKey(notice))
    emitPush('bulletins.myNotices', {})
    return result
}
