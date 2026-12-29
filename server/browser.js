// Made with AI
// FXServer only. The listener and all credentials live for this resource's lifetime.
// Lua owns character access, callback policy and document membership.
;(() => {
    'use strict'
    const http = require('node:http')
    const https = require('node:https')
    const crypto = require('node:crypto')
    const { crc32 } = require('node:zlib')
    const fs = require('node:fs')
    const path = require('node:path')
    const { URL } = require('node:url')
    const { Buffer } = require('node:buffer')
    const { TextDecoder } = require('node:util')

    const resource = GetCurrentResourceName()
    const prefix = 'blue_mdt:web:'
    const MiB = 1024 * 1024
    const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'
    const types = {
        '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
        '.woff2': 'font/woff2', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp',
    }
    const operations = new Map([
        ['/api/pair', 1024], ['/api/logout', 1024], ['/api/select', 1024],
        ['/api/call', 2 * MiB], ['/api/awareness', 10 * 1024], ['/api/image', 4 * MiB],
    ])
    const imagePurposes = new Set(['officer.photo', 'officer.managed', 'person.mugshot', 'case.attachment', 'evidence.photo', 'court.attachment'])
    const extensions = new Map([['image/jpeg', 'jpg'], ['image/png', 'png'], ['image/webp', 'webp']])
    const token = () => crypto.randomBytes(32).toString('base64url')
    const object = value => value !== null && typeof value === 'object' && !Array.isArray(value)
    const validText = (value, limit) => typeof value === 'string' && value.length > 0 && value.length <= limit && !/[\x00-\x1f\x7f]/.test(value)
    const hostname = name => typeof name === 'string' && name.length <= 253 &&
        name.split('.').every(label => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(label))
    const ok = data => ({ ok: true, data })
    const fail = error => ({ ok: false, error })
    const expired = fail('web_session')
    const busy = fail('busy')
    const limited = fail('rate_limited')

    // No URL is ever interpreted as a filesystem path. Only flat, regular build assets are indexed.
    function preload() {
        const root = path.join(GetResourcePath(resource), 'web', 'build')
        const index = path.join(root, 'index.html')
        const assets = path.join(root, 'assets')
        if (!fs.lstatSync(root).isDirectory() || !fs.lstatSync(index).isFile() || !fs.lstatSync(assets).isDirectory()) throw Error()
        const html = fs.readFileSync(index, 'utf8')
            .replace(/<script\b(?![^>]*\bsrc\s*=)[^>]*>[\s\S]*?<\/script>/gi, '') // NUI dev switch
            .replace(/<head>/i, '<head><meta name="blue-mdt-web" content="1">')
        if (!html.includes('name="blue-mdt-web"')) throw Error()
        const files = new Map([['/', { type: 'text/html; charset=utf-8', body: Buffer.from(html) }]])
        for (const file of fs.readdirSync(assets, { withFileTypes: true })) {
            const type = types[path.extname(file.name)]
            if (!type || !file.isFile() || !/^[\w-][\w.-]*$/.test(file.name)) continue
            files.set('/assets/' + file.name, { type, body: fs.readFileSync(path.join(assets, file.name)) })
        }
        if (!files.has('/assets/index.js')) throw Error()
        return files
    }

    function configure(raw) {
        const cfg = JSON.parse(raw)
        const url = new URL(cfg.origin)
        const tls = url.protocol === 'https:'
        const tailscale = cfg.tailscale === true
        // A Serve address must never fall back to the ordinary HTTPS proxy mode.
        const tsHost = url.hostname.endsWith('.ts.net') || url.hostname === 'ts.net'
        if ((cfg.tailscale !== undefined && typeof cfg.tailscale !== 'boolean') ||
            tsHost !== tailscale || (tailscale && (!tls || url.port || url.hostname.split('.').length !== 4))) throw Error()
        if (!Number.isInteger(cfg.port) || cfg.port < 1 || cfg.port > 65535 || url.origin !== cfg.origin || !hostname(url.hostname) ||
            (!tls && (url.protocol !== 'http:' || url.hostname !== '127.0.0.1' || Number(url.port || 80) !== cfg.port)) ||
            !validText(cfg.name, 128) || !Number.isInteger(cfg.idleMinutes) || cfg.idleMinutes < 1 || cfg.idleMinutes > 1440 ||
            !Number.isInteger(cfg.maxHours) || cfg.maxHours < 1 || cfg.maxHours > 168) throw Error()

        const hosts = cfg.imageHosts
        const images = hosts === false ? 'https:' : (Array.isArray(hosts) ? hosts : [])
            .filter(hostname).map(h => 'https://' + h).join(' ')
        const csp = "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; " +
            "script-src 'self'; style-src 'self' 'unsafe-inline'; font-src 'self'; " +
            "connect-src 'self'; img-src 'self' data: blob: " + images
        const cookie = (tls ? '__Host-' : '') + 'blue_mdt'
        const convar = value => typeof value === 'string' && /^[A-Za-z0-9_.-]{1,96}$/.test(value)
        let upload
        if (convar(cfg.upload?.convar) && Number.isInteger(cfg.upload.maxBytes) && cfg.upload.maxBytes > 0) {
            upload = {
                maxBytes: Math.min(operations.get('/api/image'), cfg.upload.maxBytes),
                convar: cfg.upload.convar,
                legacyConvar: convar(cfg.upload.legacyConvar) ? cfg.upload.legacyConvar : undefined,
            }
        }
        return {
            origin: cfg.origin, host: url.host, port: cfg.port, tls, csp, cookie, upload, tailscale,
            info: { name: cfg.name },
            idle: cfg.idleMinutes * 60000, lifetime: cfg.maxHours * 3600000,
        }
    }

    // Cfx natives, including local event dispatch, must run on the server thread.
    function listen(name, fn) {
        on(prefix + name, (...args) => {
            const invoker = GetInvokingResource()
            if (!invoker || invoker === resource) fn(...args)
        })
    }
    const notify = (name, ...args) => setImmediate(() => emit(prefix + name, ...args))
    let config, files, server, timer, ready = false
    let nextSource = 1000000, nextRequest = 1
    const codes = new Map(), sessions = new Map(), sources = new Map(), pending = new Map()
    let queued = 0

    // The reverse proxy shares one loopback address. Never take client IPs from forwarding headers.
    function bucket(capacity, perSecond) {
        let available = capacity, last = Date.now()
        return () => {
            const now = Date.now()
            available = Math.min(capacity, available + Math.max(0, now - last) * perSecond / 1000)
            last = now
            if (available < 1) return false
            available--
            return true
        }
    }
    const acceptRequest = bucket(1024, 384), acceptPair = bucket(24, 1)

    function dropCodes(citizenid) {
        for (const [key, item] of codes) if (item.identity.citizenid === citizenid) codes.delete(key)
    }
    listen('issue', (id, raw) => {
        if (!Number.isSafeInteger(id)) return
        let input
        try { input = JSON.parse(raw) } catch {}
        if (!ready || !validText(input?.citizenid, 64) || !validText(input?.license, 128)) {
            return notify('issued', id, '{}')
        }
        const { citizenid, license } = input
        dropCodes(citizenid)
        if (codes.size >= 1024) return notify('issued', id, '{}')
        let code
        do {
            code = ''
            for (let i = 0; i < 12; i++) code += alphabet[crypto.randomInt(alphabet.length)]
        } while (codes.has(code))
        codes.set(code, { identity: { citizenid, license }, expires: Date.now() + 120000 })
        notify('issued', id, JSON.stringify({ code, expiresIn: 120 }))
    })

    function closeSource(s, resourceStopping = false) {
        if (s.src === undefined) return
        const src = s.src
        sources.delete(src)
        s.src = s.selected = s.desk = undefined
        s.upload?.cancel?.()
        queued -= s.bytes
        s.bytes = s.events.length = 0
        s.finishPoll?.(expired)
        // Resource stop is already on the Cfx thread, with no next tick.
        if (resourceStopping) emit(prefix + 'close', src)
        else notify('close', src)
    }
    function closeSession(s, resourceStopping = false) {
        if (!s || !sessions.delete(s.key)) return
        closeSource(s, resourceStopping)
        for (const request of pending.values()) if (request.session === s) request.finish(expired)
    }
    function live(s) {
        if (!s || sessions.get(s.key) !== s) return false
        if (Date.now() < Math.min(s.idle, s.expires)) return true
        closeSession(s)
        return false
    }
    function sweep() {
        const now = Date.now()
        for (const [key, value] of codes) if (value.expires <= now) codes.delete(key)
        for (const s of sessions.values()) live(s)
    }
    listen('expired', src => closeSession(sources.get(src)))
    listen('revoke', citizenid => {
        if (!validText(citizenid, 64)) return
        dropCodes(citizenid)
        for (const s of sessions.values()) {
            if (s.identity.citizenid === citizenid) closeSession(s)
        }
    })

    function bridge(s, request) {
        if (!live(s)) return Promise.resolve(expired)
        if (pending.size >= 128 || s.inFlight >= 12) return Promise.resolve(busy)
        const id = nextRequest++
        const key = s.key
        s.inFlight++
        return new Promise(resolve => {
            const finish = result => {
                if (!pending.delete(id)) return
                clearTimeout(timeout)
                s.inFlight--
                if (!live(s) || s.key !== key || (request.src !== undefined && s.src !== request.src)) return resolve(expired)
                if (result.error === 'web_session') closeSession(s)
                resolve(result)
            }
            const timeout = setTimeout(() => finish(fail('no_response')), 20000)
            pending.set(id, { session: s, finish })
            setImmediate(() => {
                if (!pending.has(id)) return
                if (!live(s) || s.key !== key || (request.src !== undefined && s.src !== request.src)) return finish(expired)
                try { emit(prefix + 'request', id, JSON.stringify(request)) }
                catch { finish(fail('server_error')) }
            })
        })
    }
    listen('response', (id, raw) => {
        const request = pending.get(id)
        if (!request) return
        let reply
        try { if (typeof raw === 'string' && Buffer.byteLength(raw) <= 8 * MiB) reply = JSON.parse(raw) } catch {}
        if (reply?.ok === true) return request.finish(ok(reply.data))
        const code = reply?.ok === false && typeof reply.error === 'string' && /^[a-z][a-z0-9_]{0,63}$/.test(reply.error)
        request.finish(fail(code ? reply.error : 'server_error'))
    })

    async function characters(s) {
        const reply = await bridge(s, { op: 'characters', identity: s.identity })
        if (!reply.ok && reply.error !== 'no_access') return reply
        let rows = reply.data?.characters
        if (!reply.ok) rows = []
        if (object(rows) && !Object.keys(rows).length) rows = [] // Lua encodes some empty tables as objects.
        if (!Array.isArray(rows)) return fail('server_error')
        if (!live(s)) return expired
        const citizenid = s.identity.citizenid
        const row = rows.find(item => item?.citizenid === citizenid)
        if (!row) {
            const denied = s.selected ? expired : fail('no_access')
            closeSession(s)
            return denied
        }
        const character = {
            citizenid, name: typeof row.name === 'string' ? row.name : citizenid,
            jobLabel: typeof row.jobLabel === 'string' ? row.jobLabel : '',
            gradeLabel: typeof row.gradeLabel === 'string' ? row.gradeLabel : '',
        }
        return ok({ ...config.info, characters: [character], selected: s.selected })
    }

    function readCookie(req, name) {
        const matching = (req.headers.cookie || '').split(';').map(c => c.trim()).filter(c => c.startsWith(name + '='))
        if (matching.length === 1) return matching[0].slice(name.length + 1)
    }
    function cookie(res, value, seconds) {
        res.setHeader('Set-Cookie', config.cookie + '=' + value + '; Path=/; HttpOnly; SameSite=Strict; Max-Age=' +
            seconds + (config.tls ? '; Secure' : ''))
    }
    function rotate(s, res) {
        sessions.delete(s.key)
        s.key = token()
        sessions.set(s.key, s)
        cookie(res, s.key, Math.ceil((s.expires - Date.now()) / 1000))
    }
    async function authenticate(req, res, identity, serveLogin) {
        const previous = sessions.get(readCookie(req, config.cookie))
        if (sessions.size >= 256) return busy
        const now = Date.now()
        const s = {
            identity, serveLogin, key: token(), events: [], bytes: 0, inFlight: 0,
            idle: now + config.idle, expires: now + config.lifetime,
            accept: bucket(96, 40), lookup: bucket(10, 1),
        }
        // Register before asking Lua so a revoke while it waits cannot resurrect this login.
        sessions.set(s.key, s)
        const result = await characters(s)
        if (!result.ok || !live(s) || res.destroyed) {
            closeSession(s)
            return result.ok ? expired : result
        }
        closeSession(previous)
        rotate(s, res)
        return result
    }

    async function select(s, citizenid, res) {
        if (s.selecting) return busy
        if (citizenid !== s.identity.citizenid) return fail('no_access')
        s.selecting = citizenid
        try {
            const list = await characters(s)
            if (!list.ok) return list
            if (!live(s) || res.destroyed) return expired
            closeSource(s)
            const src = nextSource++
            s.src = src
            sources.set(src, s)
            const result = await bridge(s, { op: 'select', src, identity: s.identity, citizenid })
            if (!live(s) || s.src !== src) return expired
            if (!result.ok || res.destroyed) {
                closeSource(s)
                return result
            }
            if (result.data?.me?.citizenid !== citizenid) {
                closeSession(s)
                return expired
            }
            s.selected = citizenid
            rotate(s, res)
            // Cookies follow every tab. Bind the open document and its requests to this selection as well.
            s.desk = token()
            result.data.desk = s.desk
            return result
        } finally {
            s.selecting = undefined
        }
    }

    // Keep the existing Lua push/doc messages ordered. Losing part of a document stream requires a fresh session.
    listen('event', (src, raw) => {
        const s = sources.get(src)
        if (!live(s)) return
        const bytes = typeof raw === 'string' ? Buffer.byteLength(raw) : Infinity
        if (s.events.length >= 128 || s.bytes + bytes > 2 * MiB || queued + bytes > 32 * MiB) return closeSession(s)
        let event
        try { event = JSON.parse(raw) } catch {}
        if (!['push', 'doc'].includes(event?.action) || !object(event.data)) return closeSession(s)
        s.events.push({ action: event.action, data: event.data })
        s.bytes += bytes
        queued += bytes
        s.finishPoll?.()
    })

    function poll(s, res) {
        if (s.finishPoll) return busy
        return new Promise(resolve => {
            function disconnected() { finish(expired) }
            function finish(error) {
                s.finishPoll = undefined
                clearTimeout(timeout)
                res.off('close', disconnected)
                if (error || !live(s)) return resolve(expired)
                queued -= s.bytes
                s.bytes = 0
                resolve(ok({ events: s.events.splice(0) }))
            }
            const timeout = setTimeout(finish, 15000)
            s.finishPoll = finish
            res.once('close', disconnected)
            if (s.events.length) finish()
        })
    }

    function send(res, result, status) {
        if (res.destroyed || res.writableEnded) return
        const errors = { __proto__: null, web_session: 401, web_code: 403, rate_limited: 429, too_large: 413, bad_request: 400 }
        const body = JSON.stringify(result)
        res.writeHead(status || (result.ok ? 200 : errors[result.error] || 200), {
            'Content-Type': 'application/json; charset=utf-8',
        }).end(body)
    }
    const badRequest = fail('bad_request')
    const tooLarge = fail('too_large')
    function validateDepth(data, depth) {
        if (depth > 32) throw badRequest
        for (const value of Object.values(data)) {
            if (typeof value === 'number' && !Number.isFinite(value)) throw badRequest
            if (value && typeof value === 'object') validateDepth(value, depth + 1)
        }
    }
    function readBytes(req, max) {
        if (req.headers['content-encoding']) throw badRequest
        const declared = Number(req.headers['content-length'] ?? max)
        // Drain modest overruns without buffering them so the browser receives a 413 before socket close.
        if (declared > max + MiB) throw tooLarge
        return new Promise((resolve, reject) => {
            let bytes = declared <= max ? Buffer.allocUnsafe(declared) : null
            let size = 0
            req.on('data', chunk => {
                if (bytes && size + chunk.length <= bytes.length) chunk.copy(bytes, size)
                else bytes = null
                size += chunk.length
                if (size > max + MiB) reject(tooLarge)
            })
            req.once('error', () => reject(badRequest))
            req.once('end', () => {
                if (!bytes) return reject(tooLarge)
                resolve(bytes.subarray(0, size))
            })
        })
    }
    async function readBody(req, max) {
        if (!/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(req.headers['content-type'] || '')) throw badRequest
        const raw = await readBytes(req, max)
        try {
            const body = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(raw))
            if (!object(body)) throw badRequest
            validateDepth(body, 0)
            return body
        } catch { throw badRequest }
    }

    // Check the complete still-image container without expanding untrusted compressed pixel data.
    const dimensions = (width, height) => width > 0 && height > 0 && width <= 8192 && height <= 8192 && width * height <= 32000000
    function png(data) {
        if (data.length < 57 || data.toString('hex', 0, 8) !== '89504e470d0a1a0a' ||
            !dimensions(data.readUInt32BE(16), data.readUInt32BE(20))) return false
        const depths = { 0: [1, 2, 4, 8, 16], 2: [8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 16] }
        if (!depths[data[25]]?.includes(data[24]) || data[26] || data[27] || data[28] > 1) return false
        let offset = 8, compressed = 0, palette = false, ended = false, chunks = 0, zlibHeader = 0
        while (offset + 12 <= data.length && ++chunks <= 4096) {
            const length = data.readUInt32BE(offset)
            const type = data.toString('latin1', offset + 4, offset + 8)
            const end = offset + 8 + length
            if (end + 4 > data.length || !/^[a-zA-Z]{2}[A-Z][a-zA-Z]$/.test(type)) return false
            if (crc32 && crc32(data.subarray(offset + 4, end)) !== data.readUInt32BE(end)) return false
            if (offset === 8) {
                if (type !== 'IHDR' || length !== 13) return false
            } else if (type === 'PLTE') {
                if (palette || compressed || !length || length > 768 || length % 3 || [0, 4].includes(data[25])) return false
                palette = true
            } else if (type === 'IDAT') {
                if (ended || (data[25] === 3 && !palette)) return false
                // IDAT chunks can split the zlib header across a boundary.
                for (let i = 0; i < length && compressed + i < 2; i++) zlibHeader = (zlibHeader << 8) | data[offset + 8 + i]
                compressed += length
            } else if (type === 'IEND') {
                return compressed >= 8 && !length && end + 4 === data.length &&
                    (zlibHeader & 0x8f20) === 0x0800 && zlibHeader % 31 === 0
            } else {
                if (/^[A-Z]/.test(type) || ['acTL', 'fcTL', 'fdAT'].includes(type)) return false
                if (compressed) ended = true
            }
            offset = end + 4
        }
        return false
    }

    function jpeg(data) {
        if (data.length < 32 || data.readUInt16BE(0) !== 0xffd8) return false
        let offset = 2, channels = 0, quantized = false, huffman = false, scanned = false, segments = 0
        while (offset + 2 <= data.length && ++segments <= 4096) {
            if (data[offset++] !== 0xff) return false
            while (data[offset] === 0xff) offset++
            const marker = data[offset++]
            if (marker === 0xd9) return scanned && offset === data.length
            if (offset + 2 > data.length) return false
            const size = data.readUInt16BE(offset)
            if (size < 2 || offset + size > data.length) return false
            if (marker === 0xc0 || marker === 0xc1 || marker === 0xc2) {
                if (channels || size < 11 || data[offset + 2] !== 8) return false
                channels = data[offset + 7]
                if (![1, 3, 4].includes(channels) || size !== 8 + channels * 3 ||
                    !dimensions(data.readUInt16BE(offset + 5), data.readUInt16BE(offset + 3))) return false
            } else if (marker === 0xdb) quantized = size >= 67
            else if (marker === 0xc4) huffman = size >= 20
            else if (marker === 0xda) {
                const components = data[offset + 2]
                if (!quantized || !huffman || !components || components > channels || size !== 6 + components * 2) return false
                const start = offset + size
                // Ignore stuffed 0xff bytes and restart markers inside a compressed scan.
                offset = start
                while (offset + 1 < data.length) {
                    const next = data[offset + 1]
                    if (data[offset] !== 0xff) offset++
                    else if (!next || (next >= 0xd0 && next <= 0xd7)) offset += 2
                    else break
                }
                if (offset === start) return false
                scanned = true
                continue
            } else if (marker !== 0xfe && marker !== 0xdd && (marker < 0xe0 || marker > 0xef)) return false
            offset += size
        }
        return false
    }

    function webp(data) {
        if (data.length < 26 || data.toString('latin1', 0, 4) !== 'RIFF' || data.readUInt32LE(4) !== data.length - 8 ||
            data.toString('latin1', 8, 12) !== 'WEBP') return false
        let offset = 12, canvasWidth, canvasHeight, width, height, chunks = 0
        while (offset + 8 <= data.length && ++chunks <= 1024) {
            const type = data.toString('latin1', offset, offset + 4)
            const length = data.readUInt32LE(offset + 4)
            const start = offset + 8
            const end = start + length
            if (end > data.length || (length % 2 && data[end] !== 0)) return false
            if (type === 'VP8X') {
                if (offset !== 12 || length !== 10 || data[start] & 0xc3 || data.readUIntLE(start + 1, 3)) return false
                canvasWidth = 1 + data.readUIntLE(start + 4, 3)
                canvasHeight = 1 + data.readUIntLE(start + 7, 3)
            } else if (type === 'VP8L') {
                if (width !== undefined || length < 6 || data[start] !== 0x2f || data[start + 4] & 0xe0) return false
                const packed = data.readUInt32LE(start + 1)
                width = 1 + (packed & 0x3fff)
                height = 1 + ((packed >>> 14) & 0x3fff)
            } else if (type === 'VP8 ') {
                if (width !== undefined || length < 11 || (data[start] & 0x19) !== 0x10 || data.readUIntBE(start + 3, 3) !== 0x9d012a ||
                    (data.readUIntLE(start, 3) >>> 5) > length - 10) return false
                width = data.readUInt16LE(start + 6) & 0x3fff
                height = data.readUInt16LE(start + 8) & 0x3fff
            } else if (!canvasWidth || !['ALPH', 'ICCP', 'EXIF', 'XMP '].includes(type)) return false
            offset = end + length % 2
        }
        return offset === data.length && dimensions(width, height) &&
            (!canvasWidth || (canvasWidth === width && canvasHeight === height))
    }

    function uploadKey(settings, current) {
        return new Promise(resolve => setImmediate(() => {
            if (!current()) return resolve()
            try {
                let key = GetConvar(settings.convar, '').trim()
                if (!key && settings.legacyConvar) key = GetConvar(settings.legacyConvar, '').trim()
                resolve(/^[\x21-\x7e]{1,2048}$/.test(key) ? key : undefined)
            } catch { resolve() }
        }))
    }

    // The key and image bytes never enter a Lua event. No redirects, caller-supplied destination or filename.
    function postImage(job, image, mime, purpose, key) {
        const filename = 'mdt-' + purpose.replace('.', '-') + '-' + crypto.randomBytes(12).toString('hex') + '.' + extensions.get(mime)
        const body = JSON.stringify({
            base64: 'data:' + mime + ';base64,' + image.toString('base64'),
            filename, metadata: JSON.stringify({ resource: 'blue_mdt', purpose }),
        })
        return new Promise(resolve => {
            let outgoing, finished = false
            function finish(result) {
                if (finished) return
                finished = true
                clearTimeout(timeout)
                job.cancel = undefined
                resolve(result)
            }
            function abort() {
                if (finished) return
                finish(fail('upload_failed'))
                outgoing?.destroy()
            }
            const timeout = setTimeout(abort, 30000)
            job.cancel = abort
            try {
                outgoing = https.request({
                    hostname: 'api.arkser.com', port: 443, path: '/api/v3/file/base64', method: 'POST', agent: false, rejectUnauthorized: true,
                    headers: { Authorization: key, 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) },
                }, response => {
                    response.on('error', abort)
                    response.on('aborted', abort)
                    const status = response.statusCode
                    if (!(status >= 200 && status < 300)) {
                        const errors = { 401: 'upload_auth', 403: 'upload_auth', 413: 'too_large', 429: 'upload_limited' }
                        finish(fail(errors[status] || 'upload_failed'))
                        response.destroy()
                        return
                    }
                    const chunks = []
                    let bytes = 0
                    response.on('data', part => {
                        bytes += part.length
                        if (bytes > 65536) {
                            abort()
                            response.destroy()
                        } else chunks.push(part)
                    })
                    response.on('end', () => {
                        if (finished) return
                        let result
                        try { result = JSON.parse(Buffer.concat(chunks).toString('utf8')) } catch {}
                        const url = result?.data?.url
                        if (typeof url !== 'string' || (result.status && result.status !== 'ok')) return abort()
                        if (url.includes(key) || url.includes(encodeURIComponent(key))) return abort()
                        if (!validText(url, 512) || !url.startsWith('https://') || /[\s"'<>\\]/.test(url)) return finish(fail('upload_host'))
                        finish(ok({ url }))
                    })
                })
                outgoing.on('error', abort)
                outgoing.end(body)
            } catch { abort() }
        })
    }

    let uploads = 0
    async function uploadImage(req, res, s) {
        const settings = config.upload
        if (!settings) return fail('upload_unavailable')
        const purpose = req.headers['x-mdt-purpose']
        const mime = req.headers['content-type']
        if (!imagePurposes.has(purpose)) return badRequest
        if (req.headersDistinct['content-type']?.length !== 1 || !extensions.has(mime)) return fail('bad_image')
        if (s.upload) return busy
        if (uploads >= 4) return fail('upload_limited')
        if (s.nextUpload > Date.now()) return fail('cooldown')

        const { key, desk, src } = s
        const current = () => live(s) && s.key === key && s.desk === desk && s.src === src && !s.selecting && !res.destroyed
        const job = {}
        const cancel = () => job.cancel?.()
        s.upload = job
        uploads++
        res.once('close', cancel)
        try {
            const image = await readBytes(req, settings.maxBytes)
            if (!current()) return expired
            const validate = mime === 'image/png' ? png : mime === 'image/jpeg' ? jpeg : webp
            if (!validate(image)) return fail('bad_image')
            const allowed = await bridge(s, { op: 'image', src, purpose })
            if (!current()) return expired
            if (!allowed.ok) return allowed
            if (allowed.data !== true) return fail('no_permission')

            const secret = await uploadKey(settings, current)
            if (!current()) return expired
            if (!secret) return fail('upload_unavailable')
            s.nextUpload = Date.now() + 8000
            s.idle = Date.now() + config.idle
            const stored = await postImage(job, image, mime, purpose, secret)
            if (!current()) return expired
            if (!stored.ok) return stored
            const url = stored.data.url
            // Lua rechecks the character, purpose, exact upload CDN and configured display allowlist.
            const checked = await bridge(s, { op: 'imageResult', src, purpose, url })
            if (!current()) return expired
            if (!checked.ok) return checked
            return checked.data?.url === url ? ok({ url }) : fail('upload_host')
        } finally {
            res.off('close', cancel)
            s.upload = undefined
            uploads--
        }
    }
    async function api(req, res, serveLogin) {
        const route = req.url
        const key = readCookie(req, config.cookie)
        const s = sessions.get(key)
        const active = live(s)
        const desk = req.headers['x-mdt-desk']
        if (route === '/api/info' && !active) return ok(config.info)
        if (route === '/api/pair') {
            if (!acceptPair()) return limited
        } else {
            if (!active) return expired
            if (route !== '/api/select' && route !== '/api/info' &&
                (s.selecting || desk !== s.desk || (!s.selected && route !== '/api/logout'))) return expired
            if (route !== '/api/logout' && !s.accept()) return limited
            if ((route === '/api/info' || route === '/api/select') && !s.lookup()) return limited
            if (route === '/api/info') return characters(s)
            if (s.selected && desk === s.desk && req.headers['x-mdt-active'] === '1') s.idle = Date.now() + config.idle
            if (route === '/api/events') return poll(s, res)
            if (route === '/api/image') return uploadImage(req, res, s)
        }

        const emptyLogout = route === '/api/logout' && !req.headers['transfer-encoding'] && !Number(req.headers['content-length'])
        const body = emptyLogout ? {} : await readBody(req, operations.get(route))
        if (!ready || res.destroyed) return expired
        if (route === '/api/pair') {
            if (!validText(body.code, 12) || body.code.length !== 12) return fail('web_code')
            const issued = codes.get(body.code)
            codes.delete(body.code)
            if (!issued || issued.expires <= Date.now()) return fail('web_code')
            return authenticate(req, res, issued.identity, serveLogin)
        }
        if (!live(s) || s.key !== key) return expired
        if (route === '/api/logout') {
            if (s.selecting || desk !== s.desk) return expired
            closeSession(s)
            cookie(res, '', 0)
            return ok(true)
        }
        if (route === '/api/select') {
            s.idle = Date.now() + config.idle
            if (!validText(body.citizenid, 64)) return badRequest
            return select(s, body.citizenid, res)
        }
        if (!s.selected || s.selecting || desk !== s.desk) return expired
        const src = s.src
        if (route === '/api/awareness') {
            const { room, update } = body
            if (!validText(room, 128) || !validText(update, 8192) || !/^[A-Za-z0-9+/]+={0,2}$/.test(update)) return badRequest
            return bridge(s, { op: 'awareness', src, room, update })
        }
        if (route === '/api/call') {
            const { name, data = {} } = body
            if (!validText(name, 128) || !/^\w+\.[\w.]+$/.test(name) || !object(data)) return badRequest
            return bridge(s, { op: 'call', src, name, data })
        }
        return badRequest
    }

    // Serve must be the only proxy to this loopback listener. It strips client-supplied
    // identity and app headers before setting its own. Never trust a generic proxy here.
    const staffCapability = 'justbluedolphin.github.io/cap/blue-mdt'
    function staffLogin(req) {
        const headers = req.headersDistinct
        const logins = headers['tailscale-user-login']
        const grants = headers['tailscale-app-capabilities']
        if (req.socket.remoteAddress !== '127.0.0.1' || headers['tailscale-funnel-request'] ||
            logins?.length !== 1 || grants?.length !== 1 || !validText(logins[0], 1024) ||
            !logins[0].trim() || !validText(grants[0], 8192)) return
        let caps
        try { caps = JSON.parse(grants[0]) } catch { return }
        const rules = object(caps) && caps[staffCapability]
        if (Array.isArray(rules) && rules.some(rule => object(rule) && rule.access === 'staff')) return logins[0]
    }

    let requests = 0, posts = 0
    async function route(req, res) {
        res.setHeader('Content-Security-Policy', config.csp)
        res.setHeader('Cross-Origin-Resource-Policy', 'same-origin')
        res.setHeader('X-Content-Type-Options', 'nosniff')
        res.setHeader('X-Frame-Options', 'DENY')
        res.setHeader('Cache-Control', 'private, no-store')
        res.setHeader('Referrer-Policy', 'no-referrer')
        if (config.tls) res.setHeader('Strict-Transport-Security', 'max-age=31536000')
        const post = req.method === 'POST'
        const headers = req.headers
        if (!ready || req.headersDistinct.host?.length !== 1 || headers.host !== config.host ||
            ((post || headers.origin !== undefined) && headers.origin !== config.origin)) return send(res, fail('forbidden'), 403)
        if (!acceptRequest() || requests > 384 || posts > 48) return send(res, limited)
        // Check every request, including the HTML, assets, pairing and long polls.
        // The network identity stays in memory and never supplies a character or a role.
        let serveLogin
        if (config.tailscale) {
            serveLogin = staffLogin(req)
            const session = sessions.get(readCookie(req, config.cookie))
            if (!serveLogin || (session && session.serveLogin !== serveLogin)) {
                if (session) {
                    closeSession(session)
                    cookie(res, '', 0)
                }
                return send(res, expired, 403)
            }
        }
        const url = req.url
        if (req.method === 'GET') {
            if (headers['transfer-encoding'] || Number(headers['content-length'])) return send(res, badRequest)
            const file = files.get(url)
            if (file) return res.writeHead(200, { 'Content-Type': file.type }).end(file.body)
            if (url !== '/api/info' && url !== '/api/events') return send(res, fail('not_found'), 404)
        } else if (!post || !operations.has(url)) return send(res, fail('not_found'), 404)
        if (headers['sec-fetch-site'] && !['same-origin', 'none'].includes(headers['sec-fetch-site'])) return send(res, fail('forbidden'), 403)
        send(res, await api(req, res, serveLogin))
    }
    function handle(req, res) {
        requests++
        const post = req.method === 'POST'
        if (post) posts++
        route(req, res).catch(error => {
            if (res.headersSent) return res.destroy()
            if (error === badRequest || error === tooLarge) send(res, error)
            else send(res, fail('server_error'), 500)
        }).finally(() => {
            requests--
            if (post) posts--
            if (!req.complete) req.resume()
        })
    }

    function stop(resourceStopping = false) {
        ready = false
        clearInterval(timer)
        for (const s of sessions.values()) closeSession(s, resourceStopping)
        codes.clear()
        files?.clear()
        server?.close()
        server?.closeAllConnections()
        server = files = config = undefined
    }
    function failed() {
        stop()
        console.error('[blue_mdt] Browser service unavailable. Check the origin, port and bundled web build.')
        notify('ready', false)
    }
    listen('start', raw => {
        if (server) return
        try {
            config = configure(raw)
            files = preload()
            server = http.createServer({
                maxHeaderSize: 16384, headersTimeout: 8000, requestTimeout: 15000,
                keepAliveTimeout: 5000, connectionsCheckingInterval: 5000,
            }, handle)
            server.maxConnections = 512
            server.maxRequestsPerSocket = 200
            server.setTimeout(45000)
            const starting = server
            server.on('error', () => {
                if (server === starting) failed()
            })
            server.listen(config.port, '127.0.0.1', () => {
                if (server !== starting) return starting.close()
                ready = true
                timer = setInterval(sweep, 5000)
                setImmediate(() => {
                    if (ready && server === starting) emit(prefix + 'ready', true)
                })
            })
        } catch { failed() }
    })
    on('onResourceStop', name => {
        if (name === resource) stop(true)
    })
})()
