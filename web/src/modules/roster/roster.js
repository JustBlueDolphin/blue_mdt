// Made with AI. A person can have a separate roster entry in each department.
export function radioStatus(row) {
    return row.onDuty && row.canOpen && row.status !== 'offduty' ? row.status : null
}

export function unitLanes(rows) {
    const lanes = [
        { id: 'available', title: 'Available', entries: [] },
        { id: 'responding', title: 'Responding', entries: [] },
        { id: 'busy', title: 'Busy', entries: [] },
    ]
    const other = { id: 'other', title: 'Other', entries: [] }
    let unshared = 0
    for (const row of rows) {
        if (!row.onDuty) continue
        const value = radioStatus(row)
        if (!value) {
            unshared++
            continue
        }
        const id = value === 'enroute' || value === 'onscene' ? 'responding' : value
        const lane = lanes.find(group => group.id === id) ?? other
        lane.entries.push(row)
    }
    if (other.entries.length) lanes.push(other)
    return { lanes, unshared }
}

// roster.list returns the actual page size, which can be smaller than requested.
// Collect only on-duty pages for the board. The list always stays server-paged.
export async function readRoster(fetchPage, { board, query, department, duty, page, perPage }, current) {
    const scope = { query: query.trim().slice(0, 48), department }
    const filter = board ? 'on' : duty
    async function read(which, number, size) {
        const result = await fetchPage({
            ...scope, page: number, perPage: size, online: which === 'online',
            duty: which === 'on' || which === 'off' ? which : null,
        })
        if (!current()) return
        if (!result || result.page !== number || !Number.isInteger(result.perPage) || result.perPage < 1 ||
            !Number.isInteger(result.total) || result.total < 0) {
            throw new Error('The server returned an incomplete roster.')
        }
        // An empty Lua table may cross the transport as an object.
        if (result.total <= (number - 1) * result.perPage) return { ...result, rows: [] }
        if (!Array.isArray(result.rows) || !result.rows.length) throw new Error('The server returned an incomplete roster.')
        return result
    }

    async function members() {
        const first = await read(filter, board ? 1 : page, board ? 50 : perPage)
        if (!first) return
        const last = Math.max(1, Math.ceil(first.total / first.perPage))
        if (!board) {
            // A push or a saved edit may have removed the last match on this page.
            return page > last ? read(filter, last, first.perPage) : first
        }
        const rows = [...first.rows]
        for (let number = 2; number <= last; number++) {
            const next = await read('on', number, first.perPage)
            if (!next) return
            if (next.total !== first.total || next.perPage !== first.perPage) return null
            rows.push(...next.rows)
        }
        // Different pages can straddle a shift change. Never publish a partial board.
        if (rows.length !== first.total || rows.some(row => !row.onDuty) ||
            new Set(rows.map(row => row.key)).size !== first.total) return null
        return { ...first, rows }
    }

    let result = await members()
    if (result === null && current()) result = await members()
    if (!current()) return
    if (!result) throw new Error('Duty changed while loading the board. Try again.')

    // Reuse the visible page's count. Extra queries need just one row each.
    const all = !filter ? result.total : (await read('', 1, 1))?.total
    if (!current()) return
    const onDuty = filter === 'on' ? result.total : filter === 'off' ? all - result.total :
        all === 0 ? 0 : (await read('on', 1, 1))?.total
    if (!current()) return
    if (onDuty < 0 || onDuty > all) throw new Error('Staff changed while loading the roster. Try again.')
    return { ...result, all, onDuty }
}
