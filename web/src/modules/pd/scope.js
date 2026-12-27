import { session } from '$lib/session.svelte.js'
import { call, MdtError } from '$lib/api.js'

// A department filter on the DPS roster never switches the active job or training file.
export function trainingDepartment() {
    return session.me?.departments?.find(d => d.primary && d.active && d.onDutyJob &&
        (d.type === 'police' ? d.personnel : d.staffDepartment))
}

export function trainingChannel() {
    return trainingDepartment()?.type === 'police' ? 'pd' : 'pd.staff'
}

export async function trainingCall(action, data) {
    if (!data.department || data.department !== trainingDepartment()?.id) throw new MdtError('session_changed')
    return call(trainingChannel() + '.' + action, data)
}
