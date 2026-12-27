// The server supplies the visible candidates. Only rank those small batches here.
export function parseSearch(text) {
    const raw = text.trim()
    const prefix = /^[#@>]/.test(raw) ? raw[0] : ''
    let query = raw.slice(prefix.length).trim()
    const number = /^(report|case|evidence)\s*#?\s*(\d+)$/i.exec(query)
    if (number) query = number[2]
    if (/^speeding$/i.test(query)) query = 'speed'
    const digits = /^[+()\d .-]+$/.test(query) && query.replace(/\D/g, '')
    return { query, prefix, type: number?.[1].toLowerCase(), phone: !number && prefix !== '#' && digits?.length >= 3 ? digits : '' }
}

function score(item, term) {
    const title = item.title.toLowerCase()
    if (title === term || item.id?.toLowerCase() === term) return 0
    if (item.subtitle?.toLowerCase().endsWith('#' + term) || item.id?.toLowerCase() === 'w:' + term) return 1
    if (title.split(' / ')[0] === term || item.phone) return 2
    if (title.startsWith(term)) return 3
    if (title.includes(' ' + term)) return 4
    return 5
}

export function grouped(candidates, query) {
    const term = query.toLowerCase()
    const seen = new Set(), groups = new Map()
    for (const item of [...candidates].sort((a, b) => score(a, term) - score(b, term) || a.title.localeCompare(b.title))) {
        if (seen.has(item.key)) continue
        seen.add(item.key)
        if (!groups.has(item.group)) groups.set(item.group, [])
        const bucket = groups.get(item.group)
        if (bucket.length < 6) bucket.push(item)
    }
    return [...groups.values()].flat().slice(0, 30)
}

export async function lookup(parsed, call, people, applications = false) {
    const { query, prefix, type, phone } = parsed
    if (!query || prefix === '>') return []
    const [hits, directory, forms] = await Promise.all([
        call('refs.search', { query, prefix: prefix || undefined, types: type ? [type] : undefined, limit: 6 }),
        people && phone ? call('people.search', { query: phone, perPage: 6, page: 1 }) : null,
        // The list endpoint only exposes open forms this character is eligible to submit.
        applications && !type && !phone && (!prefix || prefix === '#') ?
            call('applications.list', { query, perPage: 6, page: 1 }).catch(() => null) : null,
    ])
    // people.search includes registered numbers and the current SIM. Never expose a number.
    return [
        ...(Array.isArray(hits) ? hits : []),
        ...(Array.isArray(forms?.rows) ? forms.rows : []).map(row => ({
            type: 'application_form', id: String(row.id), title: row.title, subtitle: row.department?.short,
        })),
        ...(Array.isArray(directory?.rows) ? directory.rows : []).map(row => ({
            type: 'person', id: row.citizenid, title: row.name, subtitle: row.citizenid, phone: true,
        })),
    ]
}
