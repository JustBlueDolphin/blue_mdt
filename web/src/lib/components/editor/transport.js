// Transport is independent of Svelte/Yjs so retry, chunking and draining can be tested in Node.
// Transient failures retry the same frozen transfer with backoff. Capacity refusals (the server is full,
// the update itself is valid) park it: onPark(code) shows a notice, and the whole transfer is resent later.
const TRANSIENT = ['rate_limited', 'no_response', 'server_error', 'stale', 'session_changed']
const PARKED = ['memory_limit', 'too_large']
// Refusals that no retry can change: the caller keeps the edits as a draft.
const TERMINAL = ['bad_update', 'read_only']

export class UpdateQueue {
    constructor(send, merge, encode, cap = 48 * 1024, pause = ms => new Promise(resolve => setTimeout(resolve, ms))) {
        Object.assign(this, { send, merge, encode, cap, pause, pending: [], seq: 1, onPark: () => {} })
    }
    push(update) { if (!this.cancelled) this.pending.push(update) }
    discard() { this.cancelled = true; this.pending = []; this.flight = null }
    drain() {
        if (this.draining) return this.draining
        this.draining = this.run().finally(() => { this.draining = null })
        return this.draining
    }
    async run() {
        while (!this.cancelled && this.pending.length) {
            // Freeze both bytes and input count across failed drains; later edits use the next sequence.
            if (!this.flight) {
                const count = this.pending.length
                const text = this.encode(this.merge(this.pending.slice(0, count)))
                this.flight = { count, text, seq: this.seq, total: Math.ceil(text.length / this.cap) }
            }
            const { count, text, seq, total } = this.flight
            let result, failures = 0, parks = 0
            for (let part = 1; part <= total && !this.cancelled; part++) {
                try {
                    result = await this.send({ seq, part, total, chunk: text.slice((part - 1) * this.cap, part * this.cap) })
                    failures = 0
                } catch (err) {
                    const code = err?.code ?? err
                    if (PARKED.includes(code)) {
                        // The server dropped the partial transfer: start it again from the first part.
                        this.onPark(code)
                        await this.pause(Math.min(30000, 1000 * 2 ** Math.min(parks++, 5)))
                        part = 0
                    } else if (TRANSIENT.includes(code)) {
                        // Retry until ack or bounded lifecycle cancellation.
                        await this.pause(Math.min(2000, 250 * 2 ** Math.min(failures++, 3)))
                        part--
                    } else if (!TERMINAL.includes(code) && ++failures < 3) part--
                    else throw err
                }
            }
            if (this.cancelled) return
            if (!result?.accepted || result.seq !== seq) throw new Error('Update was not acknowledged')
            if (parks) this.onPark(null)
            this.pending.splice(0, count)
            this.seq++
            this.flight = null
        }
    }
}
