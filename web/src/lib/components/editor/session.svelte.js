// One live document: a Yjs doc and awareness synced through client Lua and the server room.
//   NUI --docUpdate/docAwareness--> client --net event--> server (checks, merges) --> other editors
import { onMessage } from '$kit'
import * as Y from 'yjs'
import { Awareness, applyAwarenessUpdate, encodeAwarenessUpdate } from 'y-protocols/awareness'
import { updateYFragment, yXmlFragmentToProseMirrorRootNode } from '@tiptap/y-tiptap'
import { call, nui } from '../../api.js'
import { UpdateQueue } from './transport.js'
import { registerEditor } from '../../editorLifecycle.js'
import { session as viewer } from '../../session.svelte.js'

const toB64 = (bytes) => {
    let text = ''
    for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000))
    return btoa(text)
}
const fromB64 = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0))

const REMOTE = 'remote'

// One live session per character, mode and document: every editor of it (two tabs, a panel) shares it.
/** @type {Map<string, DocSession>} */
const live = new Map()
// The session that receives each server room's packets. Only that session may remove its own entry.
/** @type {Map<string, DocSession>} */
const receivers = new Map()
// Unsent edits of sessions that ended without delivering them (refused, closed, revoked), per character,
// mode and document. They outlive the MDT closing (the NUI page stays loaded) and come back as a draft.
/** @type {Map<string, Uint8Array>} */
const drafts = new Map()

// Journal only this editor's local Yjs changes, never the server snapshot. An acknowledgement
// can precede the SQL checkpoint, so compare against the next room snapshot before clearing.
function readJournal(key) {
    try {
        const raw = localStorage.getItem('blue_mdt.doc.' + key)
        if (raw) return fromB64(raw)
    } catch { /* memory drafts still work */ }
}

function writeJournal(key, update) {
    try {
        if (update) localStorage.setItem('blue_mdt.doc.' + key, toB64(update))
        else localStorage.removeItem('blue_mdt.doc.' + key)
        return true
    } catch { return false }
}
// Join/ready/ack failures worth waiting out: budgets, cooldowns and same-character session refreshes.
const RETRY = ['rate_limited', 'session_changed', 'stale', 'no_response']

onMessage('doc', (message) => receivers.get(message?.room)?.receive(message))

/**
 * Holds the shared session of a document for one editor. Release exactly once (later calls do nothing);
 * the last release leaves the room. A session that already ended is replaced, after its leave settles.
 * @returns {{ session: DocSession, release: () => Promise<boolean> }} release resolves true when edits became a draft
 */
export function openSession(docType, id, owner) {
    const key = `${viewer.me?.citizenid ?? ''}:${viewer.mode ?? ''}:${docType}:${id}`
    let current = live.get(key)
    if (!current || current.ended) {
        current = new DocSession(docType, id, key, current?.leaving)
        live.set(key, current)
        current.join()
    }
    const hold = { owner }
    current.holds.add(hold)
    return { session: current, release: () => current.release(hold) }
}

export class DocSession {
    // The longest a leave may take (flush, then docs.leave) before the edits become a draft. Never traps the player.
    static leaveTimeout = 2000
    status = $state('connecting') // connecting | ready | closed | error
    error = $state(null)
    canEdit = $state(false)
    members = $state([])
    typing = $state([])
    savedAt = $state(null)
    me = $state(null)
    storageFailed = $state(false)
    parked = $state(null) // a capacity refusal code while unsent edits wait for room on the server
    draft = $state(false) // unsent edits from an earlier session of this document are waiting
    missingHistory = $state(false)

    /**
     * @param {string} key character, mode and document: drafts and sharing never cross characters
     * @param {Promise<unknown>} [after] the previous session's leave; joining waits for it, so two tokens never edit at once
     */
    constructor(docType, id, key, after) {
        this.docType = docType
        this.id = String(id)
        this.key = key
        this.after = after
        this.holds = new Set()
        this.views = new Set() // Tiptap editors bound to this doc, frozen while leaving
        this.draft = drafts.has(this.key)
        this.ydoc = new Y.Doc()
        this.awareness = new Awareness(this.ydoc)
        this.room = null
        this.updates = new UpdateQueue(payload => call('docs.update', { room: this.room, token: this.token, ...payload }), list => Y.mergeUpdates(list), toB64)
        this.updates.onPark = code => { this.parked = code }
        this.unregister = registerEditor(this)
        this.timer = null
    }

    /** Ended or ending: a new editor of this document gets a fresh session. */
    get ended() { return !!this.leaving || this.left || this.status === 'closed' || this.status === 'error' }

    /** Whether any hold of `owner` (a tab key) is on this session. */
    heldBy(owner) { return [...this.holds].some(hold => hold.owner === owner) }

    release(hold) {
        if (!this.holds.delete(hold)) return Promise.resolve(false)
        return this.holds.size ? Promise.resolve(false) : this.leave()
    }

    /** Releases every hold of a tab (closing it); leaves when no other tab holds the session. */
    releaseOwner(owner) {
        for (const hold of [...this.holds]) if (hold.owner === owner) this.holds.delete(hold)
        return this.holds.size ? Promise.resolve(false) : this.leave()
    }

    join() {
        this.joining = this.connect()
        return this.joining
    }

    async connect() {
        try {
            if (this.after) await this.after
            if (this.left || this.leaving) return
            this.draft = drafts.has(this.key)
            const joined = await this.retry(() => call('docs.join', { doc: this.docType, id: this.id, clientID: this.ydoc.clientID }))
            if (this.left || this.status === 'closed') return void call('docs.leave', { room: joined.room, token: joined.token }).catch(() => {})
            this.room = joined.room
            this.token = joined.token
            receivers.set(this.room, this)
            if (joined.state) Y.applyUpdate(this.ydoc, fromB64(joined.state), REMOTE)
            if (joined.awareness) applyAwarenessUpdate(this.awareness, fromB64(joined.awareness), REMOTE)
            this.canEdit = joined.canEdit
            this.members = joined.members ?? []
            this.me = joined.me
            this.savedAt = joined.savedAt
            this.ydoc.on('update', (update, origin) => origin !== REMOTE && this.queue(update))
            this.awareness.on('update', ({ added, updated, removed }, origin) => {
                if (origin === 'local') this.sendAwareness()
                if (added.length || updated.length || removed.length) this.refreshTyping()
            })
            this.awareness.setLocalStateField('user', { name: joined.me.name, color: joined.me.colour, cid: joined.me.cid })
            await this.retry(() => call('docs.ready', { room: this.room, token: this.token }))
        } catch (err) {
            if (this.left) return
            this.status = 'error'
            this.error = err
        }
    }

    async retry(fn) {
        for (let attempt = 0; ; attempt++) {
            try { return await fn() } catch (err) {
                if (this.status === 'closed' || this.left || !RETRY.includes(err?.code ?? err)) throw err
                await new Promise(resolve => setTimeout(resolve, Math.min(5000, 500 * 2 ** attempt)))
            }
        }
    }

    queue(update) {
        // A local change after edit rights ended (before the view froze) is never sent and never dropped.
        if (!this.canEdit) return void this.dropToReadOnly([update])
        this.journal = this.journal ? Y.mergeUpdates([this.journal, update]) : update
        this.persist()
        this.updates.push(update)
        this.timer ??= setTimeout(() => this.flush().catch(err => {
            if (this.left) return
            const code = err?.code ?? err
            // Undeliverable edits are kept as a draft whatever the reason; the Editor rejoins or shows the error.
            this.keepUnsent()
            this.status = 'error'; this.error = code
        }), 100)
    }

    /**
     * Edit rights ended (permission, or the record's state such as an approved report). With unsent edits,
     * they become this document's draft and the session ends as `read_only`, so the Editor rejoins with the
     * server's copy (read only) and shows the draft notice; it is restorable once editing is allowed again.
     * Without unsent edits the view just turns read only.
     */
    dropToReadOnly(extra = []) {
        this.canEdit = false
        if (this.left || this.leaving) return
        if (!this.updates.pending.length && !extra.length) return // keepUnsent would also cancel the queue
        this.keepUnsent(extra)
        this.status = 'error'; this.error = 'read_only'
    }

    persist() {
        const draft = drafts.get(this.key)
        const all = draft && this.journal ? Y.mergeUpdates([draft, this.journal]) : draft || this.journal
        this.storageFailed = !writeJournal(this.key, all)
    }

    checkJournal() {
        const saved = readJournal(this.key)
        if (!saved) return
        const copy = new Y.Doc()
        try {
            Y.applyUpdate(copy, Y.encodeStateAsUpdate(this.ydoc))
            let changed = false
            copy.on('update', () => { changed = true })
            Y.applyUpdate(copy, saved)
            if (changed || copy.store.pendingStructs || copy.store.pendingDs) {
                drafts.set(this.key, saved)
                this.draft = true
            } else this.dropDraft()
        } catch { this.storageFailed = true }
        finally { copy.destroy() }
    }

    /** Moves undelivered edits (plus `extra` local updates) into this document's draft and stops sending. */
    keepUnsent(extra = []) {
        const unsent = [...this.updates.pending, ...extra]
        if (unsent.length) {
            const earlier = drafts.get(this.key)
            drafts.set(this.key, Y.mergeUpdates(earlier ? [earlier, ...unsent] : unsent))
            this.persist()
        }
        this.updates.discard()
        return unsent.length > 0
    }

    /**
     * Reconciles the waiting draft into this session: the server's current document plus the draft's edits,
     * applied as fresh local changes under this session's own client ID (never replaying the old structs).
     * The server checks them like any other edit; a refusal keeps them as a draft again.
     * @param {import('@tiptap/pm/model').Schema} schema
     */
    restoreDraft(schema) {
        const draft = drafts.get(this.key)
        if (!draft || !this.canEdit) return false
        const scratch = new Y.Doc()
        try {
            Y.applyUpdate(scratch, Y.encodeStateAsUpdate(this.ydoc))
            Y.applyUpdate(scratch, draft)
            // Yjs can apply only part of a journal when an earlier peer update is missing.
            // Converting that partial document would discard the unresolved edits.
            if (scratch.store.pendingStructs || scratch.store.pendingDs) {
                this.missingHistory = true
                return false
            }
            const merged = yXmlFragmentToProseMirrorRootNode(scratch.getXmlFragment('default'), schema)
            this.ydoc.transact(() => updateYFragment(this.ydoc, this.ydoc.getXmlFragment('default'), merged, { mapping: new Map(), isOMark: new Map() }), 'draft')
            this.dropDraft()
        } finally { scratch.destroy() }
        return true
    }

    dropDraft() {
        drafts.delete(this.key)
        this.draft = false
        this.missingHistory = false
        this.persist()
    }

    async flush() {
        clearTimeout(this.timer)
        this.timer = null
        await this.updates.drain()
    }

    sendAwareness() {
        if (!this.room || this.left || this.leaving || this.awarenessTimer) return
        this.awarenessTimer = setTimeout(() => {
            this.awarenessTimer = null
            nui('docAwareness', { room: this.room, update: toB64(encodeAwarenessUpdate(this.awareness, [this.ydoc.clientID])) })
        }, 100)
    }

    /** Marks this editor as typing for a moment (shown in the presence list). */
    markTyping() {
        clearTimeout(this.typingTimer)
        if (!this.awareness.getLocalState()?.typing) this.awareness.setLocalStateField('typing', true)
        this.typingTimer = setTimeout(() => this.awareness.setLocalStateField('typing', false), 2000)
    }

    refreshTyping() {
        // The editor can publish awareness synchronously while Svelte is changing
        // it to read-only. Read the latest presence once after that render.
        if (this.typingPending || this.left || this.leaving) return
        this.typingPending = true
        queueMicrotask(() => {
            this.typingPending = false
            if (this.ended) return
            const out = []
            this.awareness.getStates().forEach((state, clientId) => {
                if (clientId !== this.ydoc.clientID && state?.typing && state.user?.cid) out.push(state.user.cid)
            })
            if (out.length !== this.typing.length || out.some((cid, i) => this.typing[i] !== cid)) this.typing = out
        })
    }

    receive(message) {
        if (this.left || this.leaving || this.status === 'closed' || message.token && message.token !== this.token) return
        switch (message.kind) {
            case 'docUpdate':
                Y.applyUpdate(this.ydoc, fromB64(message.update ?? message.state), REMOTE)
                break
            case 'docState': {
                const packet = message.state
                if (packet?.token !== this.token) break
                Y.applyUpdate(this.ydoc, fromB64(packet.state), REMOTE)
                if (!this.journal) this.checkJournal()
                this.retry(() => call('docs.ack', { room: this.room, token: this.token })).then(result => {
                    if (result?.retry || this.left || this.leaving) return
                    if (result?.awareness) applyAwarenessUpdate(this.awareness, fromB64(result.awareness), REMOTE)
                    this.status = 'ready'
                }).catch(err => { if (!this.left && !this.leaving) { this.status = 'error'; this.error = err } })
                break
            }
            case 'docAwareness':
                applyAwarenessUpdate(this.awareness, fromB64(message.update), REMOTE)
                break
            case 'docPresence':
                this.members = message.members ?? []
                break
            case 'docAccess':
                if (message.canEdit) this.canEdit = true
                else this.dropToReadOnly()
                break
            case 'docClosed':
                this.keepUnsent()
                this.status = 'closed'
                this.canEdit = false
                this.error = message.reason
                break
            case 'docReject':
                // The server refused a change, so this copy has drifted: keep the unsent edits as a draft
                // and the Editor rejoins with a fresh copy, where they can be restored.
                this.keepUnsent()
                this.status = 'error'
                this.error = message.reason
                break
        }
    }

    /** Ctrl+S: save now and write a revision. */
    async save() {
        await this.flush()
        const sent = this.journal
        const result = await call('docs.snapshot', { room: this.room, token: this.token })
        if (!this.left && this.journal === sent && !this.updates.pending.length) {
            this.journal = null
            this.persist()
        }
        this.savedAt = result?.savedAt ?? Math.floor(Date.now() / 1000)
    }

    /** Ends the session now. Returns whether unsent edits were kept as a draft. */
    discard() {
        const kept = this.keepUnsent()
        clearTimeout(this.timer)
        if (this.room) call('docs.leave', { room: this.room, token: this.token }).catch(() => {})
        this.end()
        return kept
    }

    /** Releases the room and receiver (only this session's own entries) and frees the document. */
    end() {
        clearTimeout(this.typingTimer)
        clearTimeout(this.awarenessTimer)
        if (this.left) return
        this.left = true
        this.holds.clear()
        if (receivers.get(this.room) === this) receivers.delete(this.room)
        if (live.get(this.key) === this) live.delete(this.key)
        this.unregister()
        this.awareness.destroy()
        this.ydoc.destroy()
        this.status = 'closed'
    }

    /**
     * Sends what is pending, then leaves. Bounded: after `timeout`, or on any failure, the unsent edits become
     * a draft and the session ends anyway. Never rejects; resolves true when edits were kept as a draft.
     */
    leave(timeout = DocSession.leaveTimeout) {
        if (this.leaving) return this.leaving
        if (this.left) return Promise.resolve(false)
        for (const view of this.views) view.setEditable(false)
        let timer
        const graceful = (async () => {
            clearTimeout(this.typingTimer)
            clearTimeout(this.awarenessTimer)
            if (this.joining) await this.joining
            await this.flush()
            if (this.room && !this.left) await call('docs.leave', { room: this.room, token: this.token })
        })()
        const bound = new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('close_timeout')), timeout) })
        this.leaving = Promise.race([graceful, bound])
            .then(() => { this.end(); return false }, () => this.discard())
            .finally(() => clearTimeout(timer))
        graceful.catch(() => {}) // a late failure after the bound already ended the session
        return this.leaving
    }
}
