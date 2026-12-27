import { explain } from '../management/api.js'

const problems = {
    no_permission: 'You need an on-duty department role with permission for this action.',
    above_rank: 'You can only update a lower-ranked member.',
    name_taken: 'A certification already uses this name.',
    ranks_in_use: 'Members still hold this certification. You can rename the ranks, but the number of ranks must stay the same.',
    not_found: 'This member or certification is no longer available.',
    archived: 'This certification is archived. Restore it before issuing or renewing it.',
    invalid_transition: 'That action is no longer available. Check the current status.',
    stale: 'This record changed. Close this window and check the latest entry before trying again.',
    bad_request: 'Check the required fields and try again.',
}
export const problem = (err) => problems[err?.code ?? err] ?? explain(err)

export const validity = days => days ? `${days} ${days === 1 ? 'day' : 'days'}` : 'No expiry'
export const outcomes = [
    { value: 'passed', label: 'Passed' },
    { value: 'attended', label: 'Attended' },
    { value: 'followup', label: 'Follow-up needed' },
]
export const status = {
    active: { label: 'Active', tone: 'green' },
    due: { label: 'Renew soon', tone: 'amber' },
    expired: { label: 'Expired', tone: 'red' },
    revoked: { label: 'Revoked', tone: 'grey' },
}
export const eventNames = {
    issue: 'Issued', renew: 'Renewed', revoke: 'Revoked',
    promote: 'Promoted', demote: 'Demoted',
    training: 'Training', complete: 'Follow-up completed',
}
export const withinUnit = (c, award) => c && (!c.ranks?.length ||
    (c.rankLimit > 0 && (!award || award.specialtyRank <= c.rankLimit)))
export const issueOptions = (catalog, file) => catalog.filter(c => !c.archived && withinUnit(c) &&
    !file.certificates.some(a => a.certificate === c.id && a.status !== 'revoked'))

export function rankError(ranks) {
    if (ranks.some(title => !title.trim())) return 'Give each rank a title.'
    if (new Set(ranks.map(title => title.trim().toLowerCase())).size !== ranks.length) return 'Each rank needs a different title.'
    return ''
}
