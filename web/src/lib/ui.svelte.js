// Toasts, the confirm dialog and the open-dialog count (Escape closes the top dialog before the MDT).
import { errorText } from './api.js'

export const ui = $state({
    toasts: [],
    confirm: null,
    dialogs: 0,
    layers: [],
    palette: false,
    /** true while a photo is taken: the MDT hides itself */
    capturing: false,
})

let nextId = 1

/**
 * @param {string} text
 * @param {'info'|'success'|'error'} [tone]
 */
export function toast(text, tone = 'info') {
    const id = nextId++
    ui.toasts.push({ id, text, tone })
    setTimeout(() => dismiss(id), tone === 'error' ? 6000 : 3500)
}

export const toastError = (err) => toast(errorText(err), 'error')

export function dismiss(id) {
    const i = ui.toasts.findIndex((t) => t.id === id)
    if (i >= 0) ui.toasts.splice(i, 1)
}

/**
 * Asks for confirmation. Resolves true or false.
 * @param {{ title: string, body?: string, confirm?: string, danger?: boolean }} options
 */
export function confirm(options) {
    return new Promise((resolve) => {
        ui.confirm = { confirm: 'Confirm', ...options, resolve }
    })
}

export function settleConfirm(result) {
    ui.confirm?.resolve(result)
    ui.confirm = null
}
