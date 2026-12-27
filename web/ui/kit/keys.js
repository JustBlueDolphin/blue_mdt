const isTyping = (event) => event.target instanceof HTMLInputElement || event.target instanceof HTMLTextAreaElement

// Steps `value` through `options` when prevKey / nextKey is pressed. Wraps around.
export function cycleKeys(event, { options, value, prevKey, nextKey, set }) {
    if (isTyping(event) || options.length === 0) return
    const key = event.key.toLowerCase()
    const step = key === prevKey?.toLowerCase() ? -1 : key === nextKey?.toLowerCase() ? 1 : 0
    if (step === 0) return
    event.preventDefault()
    const index = options.findIndex((o) => o.value === value)
    set(options[(index + step + options.length) % options.length].value)
}
