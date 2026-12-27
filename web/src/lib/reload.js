export function throttledReload(load, delay = 2000) {
    let timer
    const trigger = () => { timer ??= setTimeout(() => { timer = null; load() }, delay) }
    trigger.cancel = () => { clearTimeout(timer); timer = null }
    return trigger
}
