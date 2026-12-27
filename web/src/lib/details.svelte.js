import { changed, merged, queue } from './autosave.js'
import { forgetRefs } from './refs.js'
import { session } from './session.svelte.js'

// One per open record. The acknowledged copy never shares a mutable object with the form.
export function recordDetails(write, reload, fail) {
    const state = $state({ form: {}, saved: null, saving: false, failed: false })
    let record, editable
    function accept(id, values, allowed) {
        const keep = record === id && editable && allowed
        state.form = keep ? merged(state.form, state.saved, values) : values
        state.saved = $state.snapshot(values)
        if (!keep) state.failed = false
        record = id
        editable = allowed
    }
    const commit = queue(async (id, generation) => {
        if (id !== record || generation !== session.generation) return false
        if (!editable || !state.saved) return true
        const edits = changed($state.snapshot(state.form), state.saved)
        if (!edits) { state.failed = false; return true }
        state.saving = true
        try {
            await write(id, edits)
            if (generation !== session.generation || id !== record) return false
            // The next read may normalise a field. It must not overwrite typing made during the write.
            Object.assign(state.saved, edits)
            state.failed = false
            forgetRefs()
            await reload()
            return true
        } catch (err) {
            if (id === record && generation === session.generation) {
                state.failed = true
                fail(err)
            }
            return false
        } finally {
            state.saving = false
        }
    })
    return { state, accept, save: () => commit(record, session.generation) }
}
