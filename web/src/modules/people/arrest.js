import { session } from '$lib/session.svelte.js'
import { call } from './api.js'

// Only the server knows which report owns this warrant's charges. A retry
// returns that report even after a lost reply or an officer change.
export async function arrestOnWarrant({ id }) {
    const generation = session.generation
    try {
        const result = await call('people.arrestWarrant', { id })
        if (generation === session.generation) return result.id
    } catch (error) {
        if (generation !== session.generation) return
        if (error.code === 'stale') throw new Error('Review the warrant and its source report. The charges may have changed.')
        if (error.code === 'charge_unavailable') throw new Error('Check the warrant against the current penal code. A charge has changed or expired.')
        throw error
    }
}
