// Live documents on the server: one Yjs doc per open room. Lua (server/core/docs.lua) owns rooms, permissions and
// rate limits; this file only merges, renders and stamps. Everything crossing to Lua is base64 or plain objects.
import * as Y from 'yjs'
import * as encoding from 'lib0/encoding'
import * as decoding from 'lib0/decoding'

const FIELD = 'default' // Tiptap's Collaboration extension writes to this XmlFragment.

/** @type {Map<string, { doc: Y.Doc, aware: Map<number, { clock: number, state: any }>, owners: Map<number, number> }>} */
const rooms = new Map()

const toB64 = (bytes) => Buffer.from(bytes).toString('base64')
const fromB64 = (text) => new Uint8Array(Buffer.from(text, 'base64'))

export const LIMITS = { depth: 32, nodes: 5000, rooms: 64, memory: 32 * 1024 * 1024, doc: 768 * 1024 }
const ATTRS = {
    paragraph: [], heading: ['level'], bulletList: [], orderedList: ['start'], listItem: [],
    blockquote: [], codeBlock: ['language'], hardBreak: [], horizontalRule: [], mdtRef: ['type', 'id'],
}
const MARK_ATTRS = { bold: [], italic: [], underline: [], strike: [], code: [], link: ['href', 'target', 'rel', 'class'] }

export function validateDocument(doc, metrics = new WeakMap(), dirty = null) {
    doc.getXmlFragment(FIELD)
    if (doc.store.pendingStructs || doc.store.pendingDs) throw new Error('pending_update')
    for (const [name, value] of doc.share) if (name !== FIELD || !(value instanceof Y.XmlFragment)) throw new Error('bad_root')
    function visit(node, depth) {
        if (depth > LIMITS.depth) throw new Error('schema_limit')
        const cached = metrics.get(node)
        if (cached && dirty && !dirty.has(node)) {
            if (depth + cached.height > LIMITS.depth) throw new Error('schema_limit')
            return cached
        }
        let count = 1, text = 0, height = 0
        if (node instanceof Y.XmlText) {
            for (const op of node.toDelta()) {
                if (typeof op.insert !== 'string') throw new Error('bad_text')
                text += op.insert.length
                for (const [name, value] of Object.entries(op.attributes ?? {})) {
                    if (!Object.hasOwn(MARK_ATTRS, name)) throw new Error('bad_mark')
                    if (name === 'link') {
                        if (!value || typeof value !== 'object' || Object.keys(value).some(k => !MARK_ATTRS.link.includes(k))) throw new Error('bad_mark')
                        for (const v of Object.values(value)) if (v !== null && (typeof v !== 'string' || v.length > 512)) throw new Error('bad_mark')
                        if (typeof value.href !== 'string' || !/^https:\/\//.test(value.href)) throw new Error('bad_link')
                    } else if (value !== true && (typeof value !== 'object' || value === null || Object.keys(value).length)) throw new Error('bad_mark')
                }
            }
        } else {
            if (node instanceof Y.XmlElement) {
                const allowed = ATTRS[node.nodeName]
                if (!allowed) throw new Error('bad_node')
                const attrs = node.getAttributes()
                for (const [k, v] of Object.entries(attrs)) {
                    if (!allowed.includes(k) || !['string', 'number', 'boolean'].includes(typeof v) || String(v).length > 128) throw new Error('bad_attribute')
                }
                if (node.nodeName === 'heading' && ![1, 2, 3].includes(Number(attrs.level))) throw new Error('bad_heading')
                if (node.nodeName === 'mdtRef' && (!REF_TYPE.test(attrs.type) || !REF_ID.test(attrs.id))) throw new Error('bad_ref')
                if (['mdtRef', 'hardBreak', 'horizontalRule'].includes(node.nodeName) && node.length) throw new Error('bad_leaf')
            } else if (!(node instanceof Y.XmlFragment)) throw new Error('bad_node')
            const children = node.toArray()
            const parent = node instanceof Y.XmlElement ? node.nodeName : 'doc'
            const inline = ['paragraph', 'heading', 'codeBlock'].includes(parent)
            const blocks = ['paragraph', 'heading', 'bulletList', 'orderedList', 'blockquote', 'codeBlock', 'horizontalRule']
            for (const child of children) {
                const name = child instanceof Y.XmlText ? 'text' : child.nodeName
                const allowed = inline ? (parent === 'codeBlock' ? ['text'] : ['text', 'hardBreak', 'mdtRef'])
                    : ['bulletList', 'orderedList'].includes(parent) ? ['listItem'] : blocks
                if (!allowed.includes(name)) throw new Error('bad_content')
                const childStats = visit(child, depth + 1)
                count += childStats.count
                text += childStats.text
                height = Math.max(height, 1 + childStats.height)
                if (count > LIMITS.nodes || text > 200000) throw new Error('schema_limit')
            }
        }
        if (count > LIMITS.nodes || text > 200000 || depth + height > LIMITS.depth) throw new Error('schema_limit')
        const result = { count, text, height }
        metrics.set(node, result)
        return result
    }
    visit(doc.getXmlFragment(FIELD), 0)
}

function withinBudget(key, size) {
    let total = size * 8 // Conservative allowance for decoded structs and render buffers.
    for (const [other, room] of rooms) if (other !== key) total += room.size * 8
    return total <= LIMITS.memory
}

export function open(key, state, maxBytes = LIMITS.doc) {
    if (rooms.has(key)) return { ok: true }
    if (rooms.size >= LIMITS.rooms) return { ok: false, error: 'room_limit' }
    const doc = new Y.Doc({ gc: true })
    try {
        if (state) {
            if (state.length > Math.ceil(maxBytes / 3) * 4) throw new Error('too_large')
            Y.applyUpdate(doc, fromB64(state))
        }
        const metrics = new WeakMap()
        validateDocument(doc, metrics)
        const size = Y.encodeStateAsUpdate(doc).length
        if (size > maxBytes || !withinBudget(key, size)) throw new Error('memory_limit')
        rooms.set(key, { doc, size, metrics, checkpoint: Y.encodeStateAsUpdate(doc), updates: [], aware: new Map(), owners: new Map(), claimed: new Map() })
        return { ok: true }
    } catch (err) { doc.destroy(); return { ok: false, error: err.message } }
}

export function close(key) {
    rooms.get(key)?.doc.destroy()
    rooms.delete(key)
}
export function state(key) {
    const room = rooms.get(key)
    return room ? toB64(Y.encodeStateAsUpdate(room.doc)) : null
}

// IDs are reserved at join, before any awareness or structs are accepted. A claim lasts while its player
// uses it; an ID with structs in the document stays unclaimable forever through the store check, so
// releasing claims keeps the map bounded by the members without weakening the ownership check.
export function join(key, src, clientID) {
    const room = rooms.get(key)
    if (!room || !Number.isInteger(clientID) || clientID < 0 || clientID > 0xffffffff) return false
    if (room.owners.get(src) === clientID) return true
    if (room.claimed.has(clientID) || room.doc.store.clients.has(clientID)) return false
    if (room.owners.has(src)) room.claimed.delete(room.owners.get(src))
    room.owners.set(src, clientID)
    room.claimed.set(clientID, src)
    return true
}
export const claims = key => rooms.get(key)?.claimed.size ?? 0

export function apply(key, update, maxBytes, src) {
    const room = rooms.get(key)
    if (!room || typeof update !== 'string') return { ok: false, error: 'not_found' }
    let applied = false
    try {
        if (update.length > Math.ceil(maxBytes / 3) * 4) throw new Error('too_large')
        const bytes = fromB64(update)
        const decoded = Y.decodeUpdate(bytes)
        const owner = room.owners.get(src)
        if (owner === undefined) throw new Error('bad_client')
        for (const struct of decoded.structs) {
            if (struct.id.client !== owner && struct.id.clock + struct.length > (room.doc.store.clients.get(struct.id.client)?.at(-1)?.id.clock + room.doc.store.clients.get(struct.id.client)?.at(-1)?.length || 0)) throw new Error('foreign_client')
        }
        // A conservative upper bound; compact only near the limit or every 64 updates.
        let size = room.size + bytes.length
        if (size > maxBytes || room.updates.length >= 64) {
            room.checkpoint = Y.encodeStateAsUpdate(room.doc)
            room.updates = []
            room.size = room.checkpoint.length
            size = room.size + bytes.length
        }
        if (size > maxBytes) throw new Error('too_large')
        if (!withinBudget(key, size)) throw new Error('memory_limit')
        const dirty = new Set()
        const observe = transaction => {
            for (const node of transaction.changed.keys()) {
                for (let parent = node; parent; parent = parent.parent) dirty.add(parent)
            }
        }
        room.doc.on('afterTransaction', observe)
        applied = true
        try { Y.applyUpdate(room.doc, bytes) } finally { room.doc.off('afterTransaction', observe) }
        validateDocument(room.doc, room.metrics, dirty)
        room.updates.push(bytes)
        room.size = size
        return { ok: true }
    } catch (err) {
        // Expensive reconstruction is limited to rejected updates. Accepted keystrokes touch only
        // changed subtrees and append a bounded delta log, without cloning/encoding the whole doc.
        if (applied) {
            room.doc.destroy()
            room.doc = new Y.Doc({ gc: true })
            Y.applyUpdate(room.doc, room.checkpoint)
            for (const bytes of room.updates) Y.applyUpdate(room.doc, bytes)
            room.metrics = new WeakMap()
            validateDocument(room.doc, room.metrics)
        }
        return { ok: false, error: ['too_large', 'memory_limit'].includes(err.message) ? err.message : 'bad_update' }
    }
}

// ---------- Sanitised render ----------

const escape = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c])

const BLOCKS = {
    paragraph: () => ['<p>', '</p>'],
    heading: (a) => {
        const level = Math.min(3, Math.max(1, Number(a.level) || 2))
        return [`<h${level}>`, `</h${level}>`]
    },
    bulletList: () => ['<ul>', '</ul>'],
    orderedList: (a) => {
        const start = Number.isInteger(Number(a.start)) && Number(a.start) > 1 ? ` start="${Number(a.start)}"` : ''
        return [`<ol${start}>`, '</ol>']
    },
    listItem: () => ['<li>', '</li>'],
    blockquote: () => ['<blockquote>', '</blockquote>'],
    codeBlock: () => ['<pre><code>', '</code></pre>'],
}

const MARKS = [
    ['link', (v) => (v && typeof v.href === 'string' && /^https:\/\/[^\s"'<>]+$/.test(v.href) ? [`<a href="${escape(v.href)}" target="_blank" rel="noopener noreferrer">`, '</a>'] : null)],
    ['bold', () => ['<strong>', '</strong>']],
    ['italic', () => ['<em>', '</em>']],
    ['underline', () => ['<u>', '</u>']],
    ['strike', () => ['<s>', '</s>']],
    ['code', () => ['<code>', '</code>']],
]

const REF_TYPE = /^[A-Za-z0-9_]{1,32}$/
const REF_ID = /^[A-Za-z0-9\-_:.]{1,64}$/

function renderText(node, out) {
    for (const op of node.toDelta()) {
        if (typeof op.insert !== 'string') continue
        let html = escape(op.insert)
        out.text.push(op.insert)
        const attrs = op.attributes ?? {}
        for (let i = MARKS.length - 1; i >= 0; i--) {
            const [name, wrap] = MARKS[i]
            if (!attrs[name]) continue
            const tags = wrap(attrs[name])
            if (tags) html = tags[0] + html + tags[1]
        }
        out.html.push(html)
    }
}

function renderChildren(parent, out) {
    for (const child of parent.toArray()) {
        if (child instanceof Y.XmlText) renderText(child, out)
        else if (child instanceof Y.XmlElement) renderElement(child, out)
    }
}

function renderElement(el, out) {
    const name = el.nodeName
    const attrs = el.getAttributes()

    if (name === 'hardBreak') {
        out.html.push('<br>')
        out.text.push('\n')
        return
    }
    if (name === 'horizontalRule') {
        out.html.push('<hr>')
        return
    }
    if (name === 'mdtRef') {
        const type = String(attrs.type ?? '')
        const id = String(attrs.id ?? '')
        if (!REF_TYPE.test(type) || !REF_ID.test(id)) return
        // Titles are resolved per viewer when shown, so restricted records never leak through stored HTML.
        out.html.push(`<span data-ref-type="${type}" data-ref-id="${id}"></span>`)
        out.text.push(`${type === 'person' || type === 'officer' ? '@' : '#'}${id}`)
        if (out.refs.length < 500 && !out.seen.has(`${type}:${id}`)) {
            out.seen.add(`${type}:${id}`)
            out.refs.push({ type, id })
        }
        return
    }

    const block = BLOCKS[name]
    if (block) {
        const [open, end] = block(attrs)
        out.html.push(open)
        renderChildren(el, out)
        out.html.push(end)
        out.text.push('\n')
    } else {
        renderChildren(el, out) // unknown node: keep its text, drop the wrapper
    }
}

export function render(doc) {
    validateDocument(doc)
    const out = { html: [], text: [], refs: [], seen: new Set() }
    renderChildren(doc.getXmlFragment(FIELD), out)
    return { html: out.html.join(''), text: out.text.join('').replace(/\n{3,}/g, '\n\n').trim(), refs: out.refs }
}

export function snapshot(key) {
    const room = rooms.get(key)
    if (!room) return null
    const bytes = Y.encodeStateAsUpdate(room.doc)
    const { html, text, refs } = render(room.doc)
    return { state: toB64(bytes), html, text: text.slice(0, 200000), size: bytes.length, refs }
}

// ---------- Awareness (carets, selections, typing) ----------
// Wire format of y-protocols/awareness: count, then per client: clientID, clock, JSON state ("null" = gone).

function encodeAwareness(entries) {
    const enc = encoding.createEncoder()
    encoding.writeVarUint(enc, entries.length)
    for (const [clientID, clock, state] of entries) {
        encoding.writeVarUint(enc, clientID)
        encoding.writeVarUint(enc, clock)
        encoding.writeVarString(enc, JSON.stringify(state))
    }
    return toB64(encoding.toUint8Array(enc))
}

// Only the fields the editor needs survive; `user` always comes from the server.
function clean(state, identity) {
    if (!state || typeof state !== 'object') return null
    const out = { user: { name: identity.name, color: identity.color, cid: identity.cid, edit: !!identity.edit } }
    if (state.cursor && typeof state.cursor === 'object') out.cursor = state.cursor
    if (state.typing === true) out.typing = true
    return out
}

/** Stamps a client's awareness update with its real identity. Returns the update to relay, or null. */
export function awareness(key, src, update, identity) {
    const room = rooms.get(key)
    if (!room || typeof update !== 'string') return null
    let entries
    try {
        const dec = decoding.createDecoder(fromB64(update))
        const count = Math.min(decoding.readVarUint(dec), 4)
        entries = []
        for (let i = 0; i < count; i++) {
            entries.push([decoding.readVarUint(dec), decoding.readVarUint(dec), JSON.parse(decoding.readVarString(dec))])
        }
    } catch {
        return null
    }

    const out = []
    for (const [clientID, clock, state] of entries) {
        if (room.owners.get(src) !== clientID) return null
        const stamped = clean(state, identity)
        const previous = room.aware.get(clientID)
        const nextClock = Math.max(clock, (previous?.clock ?? -1) + 1)
        if (stamped) room.aware.set(clientID, { clock: nextClock, state: stamped })
        else room.aware.delete(clientID)
        out.push([clientID, nextClock, stamped])
    }
    return out.length ? encodeAwareness(out) : null
}

export function awarenessAll(key) {
    const room = rooms.get(key)
    if (!room || room.aware.size === 0) return null
    return encodeAwareness([...room.aware].map(([id, a]) => [id, a.clock, a.state]))
}

/** Forgets a player's caret. Returns the removal to relay, or null. */
export function leave(key, src) {
    const room = rooms.get(key)
    const clientID = room?.owners.get(src)
    if (clientID === undefined) return null
    room.owners.delete(src)
    room.claimed.delete(clientID)
    const old = room.aware.get(clientID)
    room.aware.delete(clientID)
    return encodeAwareness([[clientID, (old?.clock ?? 0) + 1, null]])
}
