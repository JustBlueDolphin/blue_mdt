// Labels, tones and small helpers shared by the records pages.
import { call, errorText, onPush } from '$lib/api.js'
import { throttledReload } from '$lib/reload.js'
import { open } from '$lib/router.svelte.js'
import { can, session } from '$lib/session.svelte.js'
import { toast } from '$lib/ui.svelte.js'

const options = (map) => Object.entries(map).map(([value, label]) => ({ value, label }))

export const REPORT_KINDS = { incident: 'Incident', arrest: 'Arrest', traffic: 'Traffic', use_of_force: 'Use of force', investigation: 'Investigation', other: 'Other' }
export const REPORT_STATUS = {
    draft: { label: 'Draft', tone: 'grey' },
    published: { label: 'Published', tone: 'green' },
    submitted: { label: 'Awaiting approval', tone: 'amber' },
    approved: { label: 'Approved', tone: 'green' },
    returned: { label: 'Returned', tone: 'red' },
}
export const ROLES = { suspect: 'Suspects', victim: 'Victims', witness: 'Witnesses', officer: 'Officers' }

export const CASE_STATUS = {
    open: { label: 'Open', tone: 'blue' },
    active: { label: 'Active', tone: 'green' },
    pending: { label: 'Pending', tone: 'amber' },
    cold: { label: 'Cold', tone: 'grey' },
    closed: { label: 'Closed', tone: 'grey' },
}
export const PRIORITY = {
    critical: { label: 'Critical', tone: 'red' },
    high: { label: 'High', tone: 'amber' },
    normal: { label: 'Normal', tone: 'blue' },
    low: { label: 'Low', tone: 'grey' },
}

export const EVIDENCE_KINDS = {
    weapon: 'Weapon', drug: 'Drugs', document: 'Document', digital: 'Digital', clothing: 'Clothing', vehicle_part: 'Vehicle part',
    biological: 'Biological', money: 'Money', photo: 'Photo', other: 'Other',
}
export const EVIDENCE_STATUS = {
    held: { label: 'In custody', tone: 'green' },
    released: { label: 'Released', tone: 'blue' },
    destroyed: { label: 'Destroyed', tone: 'grey' },
}
export const CUSTODY_ACTIONS = { collected: 'Collected', transfer: 'Transferred', released: 'Released', destroyed: 'Destroyed' }
export const CHARGE_CLASS = { felony: { label: 'Felony', tone: 'red' }, misdemeanor: { label: 'Misdemeanor', tone: 'amber' }, infraction: { label: 'Infraction', tone: 'blue' } }

export const kindOptions = options(REPORT_KINDS)
export const evidenceKindOptions = options(EVIDENCE_KINDS)
export const statusOptions = (map) => Object.entries(map).map(([value, s]) => ({ value, label: s.label }))

// Membership shapes the list shortcuts only. Each report's owner determines its workflow.
export function reportStatusOptions() {
    const scope = session.me?.superadmin ? session.departments : session.me?.departments?.filter(d => d.active)
    const all = statusOptions(REPORT_STATUS)
    if (!scope?.length) return all
    const police = scope.some(d => d.type === 'police')
    const other = scope.some(d => d.type !== 'police')
    return all.filter(({ value }) => value === 'draft' || (value === 'published' ? police : other))
}

// Error codes this module adds; everything else falls back to errorText().
const ERRORS = {
    dispatch_disabled: 'Dispatch reports are turned off on this server.',
    dispatch_unavailable: 'Dispatch is unavailable. Try again when the board is back.',
    shared_report_restricted: 'This call already has a report. Ask its owning department for access.',
    no_location: 'No street found. Enter the location by hand.',
    no_vehicle_ahead: 'No vehicle within 15 metres in front of you.',
    bad_title: 'Give it a title.',
    bad_status: 'That step does not fit the current status.',
    report_conflict: 'Another officer changed the people or charges. Your change was not saved. Check the updated lists before retrying.',
    report_in_use: 'This report is linked to a warrant and must be kept.',
    report_locked: 'Locked: a submitted report changes only after it is returned, an approved one after it is reopened.',
    own_report: 'Someone else has to approve your report.',
    penal_code_unavailable: 'The penal code is not available on this server.',
    charge_unavailable: 'That charge is no longer in the penal code.',
    not_a_suspect: 'Charges go on suspects.',
    unknown_person: 'That person could not be found.',
    unknown_locker: 'That locker is not available.',
    reason_required: 'Give a reason for the custody change.',
    evidence_closed: 'This evidence was released or destroyed.',
    linked_frozen_report: 'It is linked to a submitted or approved report. Unlink it after that report is returned or reopened.',
    same_holder: 'It already holds the evidence.',
    one_lead: 'A case has one lead officer.',
    too_many: 'That is more than the limit.',
    id_unavailable: 'The server could not create an id. Try again.',
}
export const recordError = (err) => ERRORS[err?.code] ?? null

/** A traffic report in one press, with the car in front of the officer when there is one. */
let stopping = false
let pendingStop = null
// Opening the saved draft from the reports list also completes the handoff.
export function stopOpened(id) {
    if (pendingStop?.id === id) pendingStop = null
}
export async function trafficStop() {
    if (stopping) return
    const generation = session.identity
    stopping = true
    try {
        let id = pendingStop?.generation === generation ? pendingStop.id : null
        if (!id) {
            const here = can('reports.view') ? await call('records.here').catch(() => null) : null
            if (generation !== session.identity) return
            const created = await call('records.reports.create', { title: 'Traffic stop', kind: 'traffic', location: here?.location ?? '', occurred: Math.floor(Date.now() / 1000) })
            if (generation !== session.identity) return
            id = created.id
            if (can('vehicle.view') && can('reports.edit')) await call('records.reports.front', { id }).catch(() => {}) // can retry from the report
        }
        if (generation !== session.identity) return
        if (open('report', { id })) pendingStop = null
        else if (can('reports.view')) {
            pendingStop = { id, generation }
            toast('Draft saved. Close a tab and press Traffic stop again to open it.')
        } else toast('Traffic stop saved. You need report access to open it.')
    } catch (err) {
        if (generation === session.identity) toast(recordError(err) ?? errorText(err), 'error')
    } finally { stopping = false }
}

/** An <input type="datetime-local"> value -> unix seconds, 0 when empty. */
export const fromLocalInput = (value) => (value ? Math.floor(new Date(value).getTime() / 1000) : 0)

/** Reloads (throttled) when a record of `type` changes, or only `id` when given. Use inside $effect. */
export function watchRecords(type, reload, id = null) {
    const trigger = throttledReload(reload, 600)
    const off = onPush('records.changed', (data) => {
        if (data?.type === type && (id === null || data.id === id())) trigger()
    })
    return () => {
        off()
        trigger.cancel()
    }
}
