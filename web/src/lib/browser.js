// Only the resource's HTTP listener marks its own HTML. The sample preview and
// the in-game NUI share the build but must never send browser account requests.
export const website = typeof document !== 'undefined' && !!document.querySelector?.('meta[name="blue-mdt-web"][content="1"]')

// Never trust postMessage from another browser window as a FiveM event.
let interacted = false
if (website) {
    // Automatic polls and roster refreshes must not keep a forgotten session open.
    for (const type of ['pointerdown', 'keydown', 'wheel', 'input']) {
        window.addEventListener(type, event => { if (event.isTrusted) interacted = true }, { capture: true, passive: true })
    }
    window.addEventListener('message', event => event.stopImmediatePropagation(), true)
    // A missed drop must not navigate the tab away from a report or open a local file.
    const keepPage = event => {
        if (event.dataTransfer?.types.includes('Files')) event.preventDefault()
    }
    window.addEventListener('dragover', keepPage)
    window.addEventListener('drop', keepPage)
    window.addEventListener('pageshow', event => { if (event.persisted) location.reload() })
}

// Only the HttpOnly cookie can authenticate a browser. A separate, in-memory
// selection token prevents a stale tab from acting as a newer signed-in user.
let desk = '', sequence = 0, onExpired, poll
const pending = new Set()
const failure = error => ({ ok: false, error })

async function request(path, data, signal, purpose, token = desk) {
    if (!website) return failure('no_access')
    const headers = {}
    const options = { headers, cache: 'no-store', credentials: 'same-origin', redirect: 'error', signal }
    const generation = sequence
    if (token) headers['X-MDT-Desk'] = token
    if (token && interacted) {
        headers['X-MDT-Active'] = '1'
        interacted = false
    }
    if (data !== undefined) {
        headers['Content-Type'] = purpose ? data.type : 'application/json'
        if (purpose) headers['X-MDT-Purpose'] = purpose
        options.method = 'POST'
        options.body = purpose ? data : JSON.stringify(data)
    }
    const abort = new AbortController()
    const cancel = () => abort.abort()
    if (signal?.aborted) return failure('session_changed')
    signal?.addEventListener('abort', cancel, { once: true })
    const timeout = setTimeout(cancel, path === 'image' ? 44000 : path === 'logout' ? 8000 : 25000)
    pending.add(abort)
    options.signal = abort.signal
    try {
        const response = await fetch('/api/' + path, options)
        const result = await response.json()
        if (generation !== sequence) return failure('session_changed')
        if (response.status === 401 || result?.error === 'web_session') {
            if (desk && path !== 'logout') expire('web_session')
            return failure('web_session')
        }
        return typeof result?.ok === 'boolean' ? result : failure('no_response')
    } catch {
        return failure(generation === sequence ? 'no_response' : 'session_changed')
    } finally {
        clearTimeout(timeout)
        pending.delete(abort)
        signal?.removeEventListener('abort', cancel)
    }
}

export const browserInfo = () => request('info')
export const pairBrowser = code => request('pair', { code })
export const browserCall = (name, data) => desk ? request('call', { name, data }) : Promise.resolve(failure('web_session'))
export const uploadImage = (purpose, file, signal) =>
    desk && purpose ? request('image', file, signal, purpose) : Promise.resolve(failure('web_session'))
export const browserNui = (name, data) =>
    name === 'docAwareness' && desk ? request('awareness', data).then(result => result.ok) : Promise.resolve(false)

function stop() {
    ++sequence
    desk = ''
    onExpired = null
    poll?.abort()
    poll = null
    for (const controller of pending) controller.abort()
    pending.clear()
    interacted = false
}

function expire(reason) {
    const close = onExpired
    stop()
    close?.(reason)
}

export async function selectBrowser(citizenid, expired) {
    stop()
    const result = await request('select', { citizenid })
    if (!result.ok) return result
    const { desk: token, ...session } = result.data ?? {}
    if (!token || session.me?.citizenid !== citizenid) return failure('web_session')
    desk = token
    onExpired = expired
    return { ok: true, data: session }
}

export async function listenBrowser(dispatch) {
    const generation = sequence
    poll?.abort()
    poll = new AbortController()
    const signal = poll.signal
    let failures = 0
    while (generation === sequence && desk && !signal.aborted) {
        const result = await request('events', undefined, signal)
        if (generation !== sequence || signal.aborted) return
        if (!result.ok) {
            if (++failures >= 3) return expire('no_response')
            await new Promise(resolve => setTimeout(resolve, 1000 * failures))
            continue
        }
        failures = 0
        const events = result.data?.events
        if (!Array.isArray(events)) continue
        for (const event of events) {
            if (generation !== sequence) return
            if (event.action === 'push' || event.action === 'doc') dispatch(event.action, event.data)
        }
    }
}

export async function logoutBrowser() {
    const token = desk
    stop()
    return request('logout', {}, undefined, undefined, token)
}
