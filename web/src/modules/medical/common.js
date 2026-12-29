import { errorText } from '$lib/api.js'

export const parts = {
    HEAD: 'Head', NECK: 'Neck', SPINE: 'Spine', UPPER_BODY: 'Chest', LOWER_BODY: 'Abdomen',
    LARM: 'Left arm', LHAND: 'Left hand', LFINGER: 'Left fingers', LLEG: 'Left leg', LFOOT: 'Left foot',
    RARM: 'Right arm', RHAND: 'Right hand', RFINGER: 'Right fingers', RLEG: 'Right leg', RFOOT: 'Right foot',
}
export const outcomes = { treated: 'Treated', admitted: 'Admitted', referred: 'Referred', dead: 'Deceased' }
export const purposes = { work: 'Work', drive: 'Driving', weapon: 'Carrying a weapon', death: 'Death' }
export const options = (map) => Object.entries(map).map(([value, label]) => ({ value, label }))
export { limit, money } from '$lib/format.js'
// DraftNotice adds the current author. Display names and the tab that opened the form may change.
export function chartContext({ id, version }, paper, author) {
    return { id, version, author, draftKey: ['medical', id, paper ? 'certificate' : 'details', version] }
}
export const hasObservations = file => !!file.can && file.scene?.near === true && !!file.scene.injuries && file.scene.bleed != null

export const summary = (data) => [
    ...Object.entries(data.injuries ?? {}).map(([key, value]) => parts[key] + ' ' + value + '/4'),
    ...(data.bleed ? ['Bleeding ' + data.bleed + '/4'] : []),
]

const errors = {
    call_unavailable: 'That dispatch call is unavailable to your service. Check the number or unlink it.',
    patient_left: 'The patient is no longer nearby. Check their identity, then save as a manual entry.',
    bed_changed: 'The patient has left or changed beds. Refresh the board.',
    beds_unavailable: 'The dispatch bed board is unavailable. Try again when dispatch is connected.',
    bill_changed: 'This bill is no longer open. Refresh the file.',
    file_changed: 'Someone else updated this file. Reopen the latest version before saving.',
    icu_changed: 'The ICU status changed. Review the latest file before continuing.',
    integration_unavailable: 'Case disclosure requires the Records module.',
    order_unavailable: 'No medical file can be opened for this. The patient needs a file, the case must be open, and a judge must have ordered it.',
    already_ordered: 'An order already exists. Open the file to read it.',
    stale: 'Access changed while the file was loading. Please retry.',
    transaction_failed: 'The entry could not be saved. Check the file before retrying.',
}
export const explain = (err) => errors[err.code] ?? errorText(err)
