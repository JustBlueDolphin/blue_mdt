// Only changed fields are written. Arrays of parties and links are whole fields.
const equal = (a, b) => a === b || JSON.stringify(a) === JSON.stringify(b)
export function changed(form, saved) {
    const edits = Object.entries(form).filter(([key, value]) => !equal(value, saved[key]))
    return edits.length ? Object.fromEntries(edits) : null
}

// Keep what is being typed locally when another editor updates a different field.
export const merged = (form, before, now) =>
    Object.fromEntries(Object.entries(now).map(([key, value]) => [key, before && !equal(form[key], before[key]) ? form[key] : value]))

export function queue(save) {
    let last = Promise.resolve()
    return (...args) => (last = last.then(() => save(...args), () => save(...args)))
}

// Text commits on blur or Enter. Let Svelte finish the select binding first.
export function autosave(node, save) {
    const commit = (event) => {
        if (event.target.matches('input, textarea') && event.type === 'focusout' ||
            event.target.matches('select') && event.type === 'change' ||
            event.target.matches('input[type=text]') && event.key === 'Enter' && !event.isComposing) save()
    }
    node.addEventListener('change', commit)
    node.addEventListener('focusout', commit)
    node.addEventListener('keydown', commit)
    return { destroy() {
        node.removeEventListener('change', commit)
        node.removeEventListener('focusout', commit)
        node.removeEventListener('keydown', commit)
    } }
}
