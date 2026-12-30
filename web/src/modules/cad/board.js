import { MAP_BOUNDS } from '../dispatch/map.js'

// Match blue_dispatch/LiveMap.svelte. Column zero starts in the west and
// row zero in the north. The fallback SVG covers a smaller world rectangle.
export const ATLAS = { minX: -5660, maxX: -5660 + 12353, minY: 8429 - 12488, maxY: 8429 }

// These resources are local to FiveM. Never send a browser preview to a
// cfx-nui hostname. The atlas files and GPLv3 licence remain in blue_dispatch.
export function atlasTiles(origin) {
    if (origin !== 'https://cfx-nui-blue_mdt') return []
    return Array.from({ length: 16 }, (_, i) =>
        'https://cfx-nui-blue_dispatch/web/build/map/' + (i % 4) + '_' + Math.floor(i / 4) + '.webp')
}

export const service = { police: 'Police', ems: 'EMS', hospital: 'Hospital', dispatch: 'Dispatch' }
export const statuses = {
    available: { label: 'Available', tone: 'green' },
    busy: { label: 'Busy', tone: 'amber' },
    enroute: { label: 'En route', tone: 'amber' },
    onscene: { label: 'On scene', tone: 'blue' },
    transporting: { label: 'Transporting', tone: 'red' },
    hospital: { label: 'At hospital', tone: 'blue' },
    out: { label: 'Out of service', tone: 'grey' },
}

// The export can omit positions and responders outside this viewer's roster.
// Build both sides of each visible assignment from the same snapshot.
export function lists(board) {
    const units = (Array.isArray(board?.units) ? board.units : []).map(unit => ({
        ...unit, key: 'unit-' + unit.citizenid, label: [unit.callsign, unit.name].filter(Boolean).join(' '), calls: [],
    })).sort((a, b) => a.label.localeCompare(b.label, undefined, { numeric: true }))
    const roster = new Map(units.map(unit => [unit.citizenid, unit]))
    const calls = (Array.isArray(board?.calls) ? board.calls : [])
        .filter(row => row.status !== 'closed')
        .map(row => ({
            ...row, key: 'call-' + row.id, label: '#' + row.id + ' ' + row.code + ' ' + row.title,
            crew: (Array.isArray(row.units) ? row.units : []).map(id => roster.get(id)).filter(Boolean),
        })).sort((a, b) => a.priority - b.priority || b.created - a.created || b.id - a.id)
    for (const row of calls) {
        for (const unit of row.crew) unit.calls.push({ key: row.key, id: row.id, label: row.label })
    }
    return { calls, units }
}

export function mapped({ x, y }, bounds = MAP_BOUNDS) {
    return Number.isFinite(x) && Number.isFinite(y) && x >= bounds.minX && x <= bounds.maxX
        && y >= bounds.minY && y <= bounds.maxY
}

export function fit(width, height, { minX, maxX, minY, maxY }) {
    const scale = Math.min(width / (maxX - minX), height / (maxY - minY))
    return { width: scale * (maxX - minX), height: scale * (maxY - minY), scale }
}

// Keep the map's proportions and centre it in the viewport. Nearby markers
// share a single target anchored at the highest-priority incident.
export function markers(items, width, height, bounds = MAP_BOUNDS) {
    const { minX, maxX, minY, maxY } = bounds
    const { scale } = fit(width, height, bounds)
    if (!scale) return []
    const groups = []
    for (const item of items) {
        if (!mapped(item, bounds)) continue
        const x = Math.max(20, Math.min(width - 20, width / 2 + (item.x - (minX + maxX) / 2) * scale))
        const y = Math.max(18, Math.min(height - 18, height / 2 + ((minY + maxY) / 2 - item.y) * scale))
        const group = groups.find(g => Math.abs(g.x - x) < 40 && Math.abs(g.y - y) < 36)
        if (group) group.items.push(item)
        else groups.push({ x, y, items: [item] })
    }
    return groups
}
