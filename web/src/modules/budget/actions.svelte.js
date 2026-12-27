import { onDestroy, tick } from 'svelte'
import { call } from '$lib/api.js'
import { confirm, settleConfirm, toast, toastError, ui } from '$lib/ui.svelte.js'

// One submission per dialog. A confirmation cannot outlive the page or a change of character.
export function actions(refresh) {
    let busy = $state(false)
    let alive = true
    let pending
    onDestroy(() => {
        alive = false
        if (pending && ui.confirm === pending) settleConfirm(false)
    })
    return {
        get busy() { return busy },
        async run(name, data, success, question) {
            if (busy || pending || !alive) return false
            try {
                if (question) {
                    const reply = confirm(question)
                    pending = ui.confirm
                    if (!await reply || !alive) return false
                    // The question gives the focus back to this dialog. Its saved fields are cleared by the write below.
                    await tick()
                    if (!alive) return false
                }
                busy = true
                const result = await call('budget.' + name, data)
                if (!alive) return false
                toast(typeof success === 'function' ? success(result) : success, 'success')
                refresh()
                return true
            } catch (err) {
                if (alive) {
                    toastError(err)
                    refresh()
                }
                return false
            } finally {
                pending = null
                busy = false
            }
        },
    }
}
