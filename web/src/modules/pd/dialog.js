// Made with AI. Check file access independently of the current list filters.
const permission = {
    hire: 'hire', pay: 'pay', employment: 'employment', catalog: 'manage',
    training: 'train', complete: 'train', grant: 'assign', remove: 'assign',
}

export const accessLost = err => ['no_permission', 'no_access', 'off_duty', 'not_found', 'restricted', 'above_rank']
    .includes(err?.code ?? err)

export async function canContinue(dialog, overview, readFile) {
    const { kind, item } = dialog
    const required = permission[kind] ?? 'certify'
    if (!overview.can[required]) return false
    if (kind === 'enrol') return overview.catalog.some(c => c.id === item.id && c.rankLimit && !c.archived)
    if (!item?.file) return true

    // The overview may now show somebody else. Check this subject's current
    // access without replacing the version or the form the user is editing.
    const citizenid = item.file.member.citizenid
    try {
        const file = await readFile(citizenid)
        return file.member.citizenid === citizenid && file.can[required] === true
    } catch (err) {
        if (accessLost(err)) return false
        throw err
    }
}
