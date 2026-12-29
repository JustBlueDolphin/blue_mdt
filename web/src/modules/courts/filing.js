export function filingNumber(type, record) {
    const year = new Date(record.created * 1000).getUTCFullYear().toString().slice(-2)
    return 'CR-' + year + '-' + (type === 'case' ? 'C' : 'R') + record.number
}

const partyKey = p => p.role + ':' + p.citizenid
const linkKey = l => l.type + ':' + l.id

// Only the source identity comes from the open tab. A report can still list a
// person whose profile the filer cannot read. Resolve the candidates together,
// bypassing the chip cache, before proposing any names or automatic readers.
export async function readFiling(call, type, id) {
    const row = type === 'case'
        ? await call('records.cases.get', { id, filing: true })
        : await call('records.reports.get', { id })
    if (row?.id !== id || !row.visibility) throw 'stale'
    const candidates = [
        ...row.people.filter(p => ['suspect', 'officer', 'witness'].includes(p.role)),
        ...(row.officers ?? []).map(o => ({ citizenid: o.citizenid, role: 'officer' })),
    ]
    // The case query returns up to 60 people and 25 officers, a report up to 40.
    const list = [...new Set(candidates.map(p => p.citizenid))].map(id => ({ type: 'person', id }))
    const names = list.length ? await call('refs.resolve', { list }) : {}
    const parties = []
    for (const { citizenid, role } of candidates) {
        const name = names['person:' + citizenid]?.title
        if (!name) continue
        const party = { citizenid, role: role === 'suspect' ? 'defendant' : role, name }
        if (!parties.some(p => partyKey(p) === partyKey(party))) parties.push(party)
    }
    const links = [{ type, id }, ...(row.reports ?? []).map(r => ({ type: 'report', id: r.id })),
        ...row.evidence.map(e => ({ type: 'evidence', id: e.id }))]
    const defendant = parties.find(p => p.role === 'defendant')
    return {
        type, id, caseNo: filingNumber(type, row), visibility: row.visibility,
        title: defendant ? 'State v. ' + defendant.name.trim().split(/\s+/).at(-1) : row.title,
        kind: defendant ? 'charge' : 'complaint', parties: parties.slice(0, 20), links: links.slice(0, 20),
        limited: parties.length > 20 || links.length > 20,
    }
}

// Carry manual additions and removals across a refresh. Never silently trim a
// user's selections when the refreshed suggestions fill the available slots.
function mergeRows(edited, before, after, key) {
    const old = new Set(before.map(key)), current = new Set(edited.map(key)), fresh = new Set(after.map(key))
    return [...after.filter(row => !old.has(key(row)) || current.has(key(row))),
        ...edited.filter(row => !old.has(key(row)) && !fresh.has(key(row)))]
}

// Return true only when the proposal changed and needs another confirmation.
export function refreshFiling(form, before, after) {
    const fields = ['title', 'caseNo', 'kind', 'visibility']
    const same = (a, b, key) => a.length === b.length && a.every(x => b.some(y => key(x) === key(y) && x.name === y.name))
    if (fields.every(k => before[k] === after[k]) && before.sourceVisibility === after.sourceVisibility &&
        before.limited === after.limited && same(before.parties, after.parties, partyKey) && same(before.links, after.links, linkKey)) return false

    for (const k of fields) if (form[k] === before[k]) form[k] = after[k]
    form.parties = mergeRows(form.parties, before.parties, after.parties, partyKey)
    form.links = mergeRows(form.links, before.links, after.links, linkKey)
    return true
}
