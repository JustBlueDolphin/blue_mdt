import { call as request, errorText } from '$lib/api.js'
export { errorText, onPush } from '$lib/api.js'
// Statuses as the server stores them, in words. A report and the record itself say the same.
const STATUS = {
 applied_xt: 'In custody', applying: 'Jail pending', time_set: 'Time set, check transport', manual_required: 'Awaiting jail', failed: 'Custody review needed', none: 'No jail',
}
export const statusText = (value) => STATUS[value] ?? String(value ?? 'unknown').replaceAll('_', ' ')
export const cityDeposit = row => row?.destination === '@city' ||
    row?.destination === '' && !!row.destination_status && row.destination_status !== 'none'
export const fineDestination = row => cityDeposit(row) ? 'City court collections' : row.destination || 'Nobody (no account)'
export const WARRANT_STATUS = {
 requested: { label: 'Waits for a judge', tone: 'amber' },
 open: { label: 'Open', tone: 'red' },
 denied: { label: 'Refused', tone: 'grey' },
 served: { label: 'Served', tone: 'green' },
 expired: { label: 'Expired', tone: 'grey' },
 withdrawn: { label: 'Withdrawn', tone: 'grey' },
 closed: { label: 'Closed', tone: 'grey' },
}
export const orderErrors = {
 sentence_unsettled: 'Resolve the fine, deposit and any remaining jail time before expunging this sentence.',
 custody_unverified: 'The prison could not verify that jail time has ended. Check the prison record and try again.',
}
const messages = {
 ...orderErrors,
 penal_code_unavailable: 'The penal code is unavailable. Try again when Legislation is loaded.',
 charge_unavailable: 'A selected charge is no longer current. Refresh the charge list and select it again.',
 person_offline: 'The citizen must be online for this action.',
 core_unavailable: 'The player service is unavailable. Try again later.',
 vin_unavailable: 'The vehicle registry is unavailable. Ask a server administrator to check the VIN service.',
 business_unavailable: 'Business banking is unavailable. Check with a server administrator before retrying.',
 city_unavailable: 'City collections are unavailable. Check the city service before retrying.',
 city_evidence_required: 'Check the reference in the city ledger and confirm the evidence.',
 custody_evidence_required: 'Check the prison record and confirm the outcome before continuing.',
 properties_unavailable: 'Property records are unavailable. Ask a server administrator to check the property service.',
 insufficient_funds: 'Insufficient bank funds. The fine remains outstanding.',
 balance_changed: 'The business balance changed. Review the deposit again to refresh it.',
 evidence_required: 'Check the account balance with the business and confirm the review evidence. Leave uncertain credits for review.',
 payment_unconfirmed: 'Confirm the citizen payment before crediting the destination.',
 retry_used: 'The one deposit retry was used. Check the receiving ledger before resolving it.',
 own_request: 'Somebody else must sign this. You asked for it.',
 bad_transition: 'This record has changed or the action is no longer available. Refresh it before choosing another action.',
}
export async function call(name, data) {
 try { return await request(name, data) }
 catch (error) { const message = messages[error.code]; if (message) throw Object.assign(new Error(message), { code: error.code }); throw error }
}
