// Talking to the server. `call` reaches any callback registered with mdt.callback(name, ...) in Lua.
import { fetchNui, onMessage } from '$kit'
import { website, browserCall, browserNui } from './browser.js'
import { beforeWrite } from './drafts.js'

const MESSAGES = {
    web_session: 'This browser session ended. Get a fresh pairing code in game.',
    web_unavailable: 'Browser access is unavailable. Check that the MDT web service is running.',
    web_code: 'That code is incorrect, expired or already used. Get a new code from Browser access in the MDT.',
    game_only: 'Use the in-game MDT for this action.',
    no_access: 'You have no MDT access.',
    off_duty: 'Go on duty first.',
    no_permission: "You don't have permission to do that.",
    restricted: 'This record is restricted.',
    not_found: 'Not found.',
    rate_limited: 'Slow down a little.',
    too_large: 'That is too large.',
    memory_limit: 'The server is full right now.',
    bad_update: 'The server refused a change.',
    snapshot_unavailable: 'The document could not be saved. Keep this tab open and try again.',
    read_only: 'This document is read only now.',
    session_changed: 'Your MDT session changed. Try again.',
    room_limit: 'Too many documents are open.',
    room_full: 'This document has too many editors.',
    bad_request: 'That request was not valid.',
    bad_url: 'Use an https image link from an allowed host.',
    bad_callsign: 'Callsigns are letters, digits, spaces and dashes.',
    callsign_taken: 'Someone else has that callsign.',
    upload_unavailable: 'Photo upload is not set up on this server.',
    upload_auth: 'Photo storage rejected the server key. Ask an administrator to check the Arkser token.',
    upload_limited: 'Photo storage is busy. Wait a moment and try again.',
    upload_host: 'The photo was uploaded, but its image host is not approved. Contact an administrator.',
    upload_failed: 'The upload failed. Paste an image link instead.',
    bad_image: 'Use a valid JPEG, PNG or WebP image.',
    capture_failed: 'The screenshot failed.',
    cooldown: 'Wait a few seconds before uploading another photo.',
    starting: 'The MDT is still starting.',
    server_error: 'Something went wrong on the server.',
    notice_required: 'Read and acknowledge the required notice to continue.',
    notice_unavailable: 'Required notices could not be checked. Try again or close the MDT.',
    no_response: 'The server did not answer.',
    stale: 'Someone else changed this meanwhile. Reload and try again.',
    busy: 'Someone else is working on this right now. Try again in a moment.',
    integration_unavailable: 'The service behind this is not running. Try again later.',
    integration_failed: 'The service behind this did not answer properly. Try again later.',
    garage_status_conflict: 'That does not match the garage. Check where the vehicle is first.',
    outside_impound_zone: 'Bring the vehicle to the drop-off point of that lot first.',
    unidentified_vehicle: 'This vehicle is not in the registry, so it cannot be impounded here.',
    scan_limit: 'Too many people are online for this search.',
    inventory_unavailable: 'Not every inventory could be checked. Try again.',
    not_mocked: 'No dev mock for this call.',
}

export class MdtError extends Error {
    constructor(code) {
        super(MESSAGES[code] ?? code)
        this.code = code
    }
}

/** The human text for an error code or MdtError. */
export const errorText = (err) => (err instanceof MdtError ? err.message : (MESSAGES[err] ?? String(err?.message ?? err)))

/**
 * Calls a server callback. Resolves with its data, rejects with an MdtError.
 * @param {string} name e.g. 'roster.list'
 * @param {object} [data]
 */
export async function call(name, data = {}) {
    const confirmed = beforeWrite(name, data)
    const res = await (website ? browserCall(name, data) : fetchNui('call', { name, data }))
    if (!res) throw new MdtError('no_response')
    if (!res.ok) {
        if (!name.startsWith('bulletins.notices.') && (res.error === 'notice_required' || res.error === 'notice_unavailable')) {
            emitPush('bulletins.noticesChanged', {})
        }
        throw new MdtError(res.error)
    }
    if (res.data !== false) confirmed?.()
    return res.data
}

/** Plain NUI callbacks handled by client Lua (not the server). */
export const nui = (name, data) => website ? browserNui(name, data) : fetchNui(name, data)

// Live pushes from mdt.push / mdt.broadcast. Use inside $effect so the listener goes away with the component:
//   $effect(() => onPush('units.changed', reload))
const listeners = new Map()

export function onPush(event, fn) {
    if (!listeners.has(event)) listeners.set(event, new Set())
    listeners.get(event).add(fn)
    return () => listeners.get(event)?.delete(fn)
}

export function emitPush(event, data) {
    listeners.get(event)?.forEach((fn) => fn(data))
}

onMessage('push', (message) => emitPush(message?.event, message?.data))
