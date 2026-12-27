// FXServer entry: the exports server/core/docs.lua calls. Built to server/dist/collab.js by `npm run build`.
import * as collab from './core.js'

const register = globalThis.exports

register('collabOpen', (key, state, maxBytes) => collab.open(key, state, maxBytes))
register('collabClose', (key) => collab.close(key))
register('collabState', (key) => collab.state(key))
register('collabJoin', (key, src, clientID) => collab.join(key, src, clientID))
register('collabApply', (key, update, maxBytes, src) => collab.apply(key, update, maxBytes, src))
register('collabSnapshot', (key) => collab.snapshot(key))
register('collabAwareness', (key, src, update, identity) => collab.awareness(key, src, update, identity))
register('collabAwarenessAll', (key) => collab.awarenessAll(key))
register('collabLeave', (key, src) => collab.leave(key, src))
