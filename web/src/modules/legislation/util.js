// Labels, tones and error text shared by the legislation pages.
import { errorText } from '$lib/api.js'
import { toast } from '$lib/ui.svelte.js'

export { money } from '$lib/format.js'

export const CLASSES = [
    { value: 'felony', label: 'Felony', tone: 'red' },
    { value: 'misdemeanor', label: 'Misdemeanor', tone: 'amber' },
    { value: 'infraction', label: 'Infraction', tone: 'blue' },
]
export const classOf = (value) => CLASSES.find((c) => c.value === value) ?? { value, label: value, tone: 'grey' }

export const BILL_STATUS = {
    draft: { label: 'Draft', tone: 'grey' },
    review: { label: 'In review', tone: 'amber' },
    vote: { label: 'Voting', tone: 'blue' },
    passed: { label: 'Passed', tone: 'green' },
    enacted: { label: 'Enacted', tone: 'green' },
    rejected: { label: 'Rejected', tone: 'red' },
    withdrawn: { label: 'Withdrawn', tone: 'grey' },
}

export const LAW_STATUS = {
    active: { label: 'In force', tone: 'green' },
    pending: { label: 'Not yet in force', tone: 'amber' },
    repealed: { label: 'Repealed', tone: 'red' },
}

export const KINDS = { new: 'New law', amend: 'Amendment', repeal: 'Repeal', enact: 'Enacted' }

const ERRORS = {
    not_draft: 'Only draft bills can be changed.',
    code_taken: 'One of the charge codes is already used by another law.',
    duplicate_code: 'Two charges have the same code.',
    bad_charge: 'Every charge needs a code, a title and a class, and whole numbers for fine, jail and points.',
    no_voters: 'Nobody selected can vote on this bill. Check the voter list and department permissions.',
    too_many_voters: 'Select up to 200 named voters.',
    revision_conflict: 'This bill changed. Review the latest version before continuing.',
    not_voting: 'This bill is not open for voting.',
    not_eligible: 'You are not one of the voters on this bill.',
    already_voted: 'You have already voted.',
    bad_status: 'The bill is no longer at that step. Reload it.',
    conflict: 'Someone else moved the bill on. Reload it.',
    busy: 'The bill is being enacted right now.',
    effective_too_early: "The effective date must be after the law's latest version.",
    bad_effective: 'Pick an effective date between now and one year ahead.',
    empty_text: 'Write the bill text before it goes to the vote.',
    still_open: 'The vote is still open.',
    reason_required: 'Say what needs changing.',
    bill_restricted: 'Justice cannot see a restricted or sealed bill. Change who can see it, then send it.',
    no_justice: 'There is no justice department to send this bill to.',
    bad_settings: 'Quorum is 0 to 100, majority 50 to 99 and the vote 1 to 720 hours.',
}

export const say = (err) => ERRORS[err?.code ?? err] ?? errorText(err)
export const fail = (err) => toast(say(err), 'error')

/** The value of an <input type="datetime-local"> -> unix seconds. */
export const fromLocalInput = (value) => (value ? Math.floor(new Date(value).getTime() / 1000) : null)

export function voterRoles(departments) {
    return departments.flatMap((d) => (d.roles ?? []).map((r) => ({
        value: r.id,
        label: `${d.short} ${r.name}${d.roleBased ? '' : ' and above'}`,
    })))
}
