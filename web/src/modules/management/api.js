// Management calls: the error texts this module's callbacks reply with. A read retries once on session_changed
// (a directory change refreshed the session while it ran). A write never retries: it may already be saved.
// A write that changes roles reloads the directory before it replies, which refreshes every session, the
// caller's included, so the reply itself can come back as session_changed. Each write carries a commit token.
// The server pushes `management.committed` with that token before replying once the change is live, and the
// token is what tells a committed write from one that really ran into a changed session.
import { call, errorText, MdtError, onPush } from '$lib/api.js'
import { toast } from '$lib/ui.svelte.js'

export const administratorSummary = 'Administrators get every MDT permission by default, including role and permission management. Explicit denials, role protections and super-admin restrictions still apply.'

const TEXTS = {
    above_rank: 'This change would affect a protected role. Ask a manager with a higher delegation priority.',
    not_held: 'You can only grant access or remove restrictions for permissions you hold.',
    default_exists: 'This department already has a base role. Turn off its automatic assignment first.',
    not_employed: 'This person needs a qualifying job in this department before you can assign a role.',
    last_admin: 'That would leave the department without an administrator who can open Management.',
    stale: 'Someone else changed this meanwhile. Reload and try again.',
    reload_failed: 'Saved, but not live yet. The MDT is paused while automatic recovery retries.',
    tags_unavailable: 'Tags cannot be changed until the server is updated.',
    type_required: 'Pick a record type to search by record id.',
    too_large: 'Too many changes at once. Save them in smaller parts.',
    name_taken: 'That name is already used.',
    short_taken: 'Another department uses that short code.',
    job_taken: 'That job belongs to another department. Ask a super-admin.',
    unknown_job: 'That job does not exist.',
    job_not_mapped: 'Map the job to the department first.',
    unknown_person: 'Nobody has that citizen ID.',
    department_in_use: 'Department still in use. Check records, applications, notices, lockers, training history and pay overrides.',
    department_has_forms: 'This department owns application forms. Keep its current type and create a separate department for the new service.',
    pay_overrides: 'Clear the affected overrides in PD Command → Ranks and pay before saving this change.',
    bad_name: 'Give it a name.',
    bad_short: 'Short codes are letters, digits and dashes.',
    bad_colour: 'Use a colour like #1971c2.',
    bad_url: 'Use an https:// image address.',
    transaction_failed: 'The database refused the change.',
}

export const explain = (err) => TEXTS[err?.code ?? err] ?? errorText(err)

/** A read: call() with one retry on session_changed. */
export async function mcall(name, data = {}) {
    try {
        return await call(name, data)
    } catch (err) {
        if (err instanceof MdtError && err.code === 'session_changed') return call(name, data)
        throw err
    }
}

// Commit tokens the server confirmed, with the result it sent. Kept briefly: the reply follows within moments.
const confirmed = new Map()
const waiting = new Map()
onPush('management.committed', (data) => {
    const token = data?.commit
    if (typeof token !== 'string') return
    const resolve = waiting.get(token)
    if (resolve) {
        waiting.delete(token)
        resolve({ result: data.result })
    } else {
        confirmed.set(token, { result: data.result })
        setTimeout(() => confirmed.delete(token), 10000)
    }
})

let counter = 0
const newToken = () => `${Date.now().toString(36)}-${(++counter).toString(36)}`

/** Resolves with the confirmation for `token`, or null after `ms`. */
function confirmation(token, ms) {
    if (confirmed.has(token)) {
        const hit = confirmed.get(token)
        confirmed.delete(token)
        return Promise.resolve(hit)
    }
    return new Promise((resolve) => {
        const timer = setTimeout(() => {
            waiting.delete(token)
            resolve(null)
        }, ms)
        waiting.set(token, (hit) => {
            clearTimeout(timer)
            resolve(hit)
        })
    })
}

/** A write: toasts the error text and resolves undefined on failure. */
export async function save(name, data, done = 'Saved', onerror = null) {
    const commit = newToken()
    try {
        const result = await call(name, { ...data, commit })
        confirmed.delete(commit)
        if (done) toast(done, 'success')
        return result ?? true
    } catch (err) {
        if (err instanceof MdtError && err.code === 'session_changed') {
            // The change went live and refreshed this session too: success, and the page reloads its data.
            const hit = await confirmation(commit, 2000)
            if (hit) {
                if (done) toast(done, 'success')
                return hit.result ?? true
            }
        }
        if (onerror) onerror(err)
        else toast(explain(err), 'error')
    }
}
