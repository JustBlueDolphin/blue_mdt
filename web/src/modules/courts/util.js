// Labels, tones and error text shared by the court pages.
import { errorText } from '$lib/api.js'
import { toLocalInput } from '$lib/format.js'
import { can, session } from '$lib/session.svelte.js'
import { toast } from '$lib/ui.svelte.js'
import { fromLocalInput } from '../legislation/util.js'

export { fromLocalInput, toLocalInput }

// A department admin has every permission in their department. Court actions also require an active DOJ role.
export const canCourt = (permission) => can(permission) && (session.me?.superadmin || session.me?.departments?.some((d) => d.type === 'doj' && d.active))

// A related record starts at least as private as its source where the viewer can seal it.
export function inheritedVisibility(source, permission) {
    if (source?.visibility === 'sealed' && can(permission + '.seal')) return 'sealed'
    return ['restricted', 'sealed'].includes(source?.visibility) ? 'restricted' : 'internal'
}

export function hearingTimeError(value) {
    const start = fromLocalInput(value)
    if (!start || toLocalInput(start) !== value) return 'Choose a valid local date and time.'
    const now = Math.floor(Date.now() / 1000)
    if (start < now - 7 * 86400 || start > now + 366 * 86400) return 'Choose a time from 7 days ago to 366 days ahead.'
    return null
}

export const DOC_KINDS = [
    { value: 'complaint', label: 'Complaint' },
    { value: 'charge', label: 'Charging document' },
    { value: 'motion', label: 'Motion' },
    { value: 'subpoena', label: 'Subpoena' },
    { value: 'warrant', label: 'Warrant' },
    { value: 'order', label: 'Order' },
    { value: 'ruling', label: 'Ruling' },
    { value: 'verdict', label: 'Verdict' },
    { value: 'sentence', label: 'Sentence' },
    { value: 'other', label: 'Other filing' },
]
export const kindLabel = (value) => DOC_KINDS.find((k) => k.value === value)?.label ?? value
/** Only a judge (court.rule) files or edits these. */
export const JUDICIAL = ['warrant', 'order', 'ruling', 'verdict', 'sentence']

export const DOC_STATUS = {
    draft: { label: 'Draft', tone: 'grey' },
    filed: { label: 'Filed', tone: 'blue' },
    pending: { label: 'Pending', tone: 'amber' },
    granted: { label: 'Granted', tone: 'green' },
    denied: { label: 'Denied', tone: 'red' },
    issued: { label: 'Issued', tone: 'green' },
    served: { label: 'Served', tone: 'blue' },
    closed: { label: 'Closed', tone: 'grey' },
    withdrawn: { label: 'Withdrawn', tone: 'grey' },
}
/** Statuses that are a ruling; only court.rule sets them. */
export const RULED = ['granted', 'denied', 'issued']

export const ROLES = [
    { value: 'defendant', label: 'Defendant' },
    { value: 'plaintiff', label: 'Plaintiff' },
    { value: 'prosecutor', label: 'Prosecutor' },
    { value: 'attorney', label: 'Defense attorney' },
    { value: 'judge', label: 'Judge' },
    { value: 'officer', label: 'Officer' },
    { value: 'witness', label: 'Witness' },
]
export const roleLabel = (value) => ROLES.find((r) => r.value === value)?.label ?? value

export const VISIBILITY = {
    internal: { label: 'Internal', tone: 'grey' },
    public: { label: 'Public', tone: 'green' },
    restricted: { label: 'Restricted', tone: 'amber' },
    sealed: { label: 'Sealed', tone: 'red' },
}

export const HEARING_KINDS = [
    { value: 'arraignment', label: 'Arraignment' },
    { value: 'bail', label: 'Bail hearing' },
    { value: 'pretrial', label: 'Pretrial' },
    { value: 'trial', label: 'Trial' },
    { value: 'sentencing', label: 'Sentencing' },
    { value: 'motion', label: 'Motion hearing' },
    { value: 'other', label: 'Other' },
]
export const hearingKind = (value) => HEARING_KINDS.find((k) => k.value === value)?.label ?? value

export const HEARING_STATUS = {
    scheduled: { label: 'Scheduled', tone: 'blue' },
    held: { label: 'Held', tone: 'green' },
    adjourned: { label: 'Adjourned', tone: 'amber' },
    cancelled: { label: 'Cancelled', tone: 'grey' },
    missed: { label: 'Missed', tone: 'red' },
}

export const ATTENDANCE = [
    { value: 'none', label: 'Not marked' },
    { value: 'attended', label: 'Attended' },
    { value: 'missed', label: 'Missed' },
    { value: 'excused', label: 'Excused' },
]

const ERRORS = {
    bad_party: 'One of the parties is not a known person.',
    bad_link: 'One of the linked records cannot be found or is not visible to you.',
    bad_url: 'One of the attachments is not an allowed image link.',
    bad_case: 'Case numbers use letters, digits, dashes and slashes only.',
    bad_parent: 'The case document this belongs to cannot be found.',
    bad_warrant: 'That warrant cannot be found or is not visible to you.',
    bad_doc: 'That court document cannot be found or is not visible to you.',
    bad_judge: 'The judge must be a known person.',
    bad_status: 'This was already decided. Reload it.',
    unpublish_first: 'Change Public to another visibility in Access before changing draft status.',
    own_filing: 'Another judge must rule on your filing.',
    own_request: 'Someone else must decide your own discovery request.',
    too_many_requests: 'You already have five open discovery requests on this document.',
    not_party: 'Only a lawyer named on this case can do that.',
    needs_access: 'Removing a party takes away their access, which needs the right to manage access.',
    judicial: 'Only a judge can change the text of this document.',
}

/** Local calendar days (not fixed 24 hours, which drift around daylight saving): unix seconds. */
export function addDays(seconds, n, hour = null) {
    const d = new Date(seconds * 1000)
    d.setDate(d.getDate() + n)
    if (hour !== null) d.setHours(hour, 0, 0, 0)
    return Math.floor(d.getTime() / 1000)
}
/** Local midnight of the Monday of the week holding `ms`. */
export function monday(ms) {
    const d = new Date(ms)
    d.setHours(0, 0, 0, 0)
    d.setDate(d.getDate() - ((d.getDay() + 6) % 7))
    return Math.floor(d.getTime() / 1000)
}

export const say = (err) => ERRORS[err?.code ?? err] ?? errorText(err)
export const fail = (err) => toast(say(err), 'error')
