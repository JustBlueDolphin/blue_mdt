// Made with AI. Keep the comparison independent of SQL / JSON object key order.
export function formOf(bill) {
    return {
        title: bill.title,
        charges: bill.charges.map(({ code, title, class: kind, fine, jail, points, description }) =>
            ({ code, title, class: kind, fine, jail, points, description: description ?? '' })),
        voters: { mode: bill.voters?.mode ?? 'people', people: [...(bill.voters?.people ?? [])], role: bill.voters?.role ?? null },
        quorum: bill.quorum, majority: bill.majority, voteHours: bill.voteHours,
    }
}

const fields = {
    title: 'Bill title', charges: 'Charges', voters: 'Voters', quorum: 'Quorum %', majority: 'Majority %', voteHours: 'Hours',
}
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b)

// A list is one choice. Never combine two conflicting sets of charges or voters
// by row position since either author could have removed or reordered rows.
export function differences(base, mine, latest) {
    return Object.entries(fields).flatMap(([key, label]) => {
        if (same(mine[key], latest[key])) return []
        const source = same(mine[key], base[key]) ? 'latest' : same(latest[key], base[key]) ? 'mine' : null
        return [{ key, label, source }]
    })
}

export function resolveDraft(base, mine, latest, choices) {
    const merged = { ...latest }
    for (const { key, source } of differences(base, mine, latest)) {
        const choice = source ?? choices[key]
        if (choice === 'mine') merged[key] = mine[key]
        else if (choice !== 'latest') return null
    }
    return merged
}

export function describeField(key, value, roles) {
    if (key === 'charges') return value.map(c =>
        [c.code, c.title, c.class, `$${c.fine}`, `${c.jail} months`, `${c.points} points`, c.description].filter(Boolean).join(' · ')
    ).join('\n') || 'No charges'
    if (key === 'voters') {
        if (value.mode === 'permission') return 'Justice members with voting rights'
        if (value.mode === 'role') return roles.find(r => r.value === value.role)?.label ?? (value.role ? `Role ${value.role}` : 'No role')
        return value.people.join(', ') || 'Nobody selected'
    }
    return value === '' || value == null ? '(blank)' : value
}
