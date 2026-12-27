const dollars = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 })
// Menu and browser preview only. The server checks job membership and permission on every call.
export function budgetRights(me, has) {
    const { job, grade, superadmin } = me ?? {}
    const judge = job === 'judge'
    const city = job === 'cityhall'
    const allowed = (key, eligible) => !!superadmin || (!!eligible && has('budget.' + key))
    const own = ['police', 'bcso', 'sasp', 'ambulance', 'hospital', 'judge', 'cityhall'].includes(job) && allowed('own', true)
    const view = allowed('view', judge || city)
    const sign = allowed('sign', judge && grade >= 2)
    const decide = allowed('decide', city && grade >= 3)
    return {
        own, view, sign, decide, settings: !!superadmin,
        draft: allowed('draft', city && grade >= 1), submit: allowed('submit', city && grade >= 3),
        freeze: allowed('freeze', judge && grade >= 2), books: allowed('books', city || judge),
        ask: own && (!!superadmin || grade >= (judge ? 2 : 3)), allRequests: decide || sign || (city && view),
    }
}
export const money = (value) => value == null ? 'Not set' : dollars.format(value)
export const whole = (value, min, max) => Number.isInteger(value) && value >= min && value <= max
export const labels = {
    police: 'LSPD', bcso: 'BCSO', sasp: 'SASP', ambulance: 'EMS', judge: 'Department of Justice',
    hospital: 'Pillbox Medical', cityhall: 'City Hall', city: 'City treasury',
    grant: 'State grant', fine: 'Police fines', radar: 'Speed cameras', court: 'Court fines', fee: 'Fees',
    sales: 'Sales', vehicle: 'Vehicle sales', fuel: 'Fuel', property: 'Property', income: 'Income',
    wages: 'Wages', vehicles: 'Vehicles', other: 'Other', seed: 'Starting balance', admin: 'Staff deposit',
    budget: 'Daily budget', extra: 'Extra funds',
}
export const taxes = ['sales', 'vehicle', 'fuel', 'property', 'income']
export const status = {
    active: { label: 'In force', tone: 'green' },
    waiting: { label: 'Awaiting signature', tone: 'amber' },
    old: { label: 'Replaced', tone: 'grey' },
    draft: { label: 'Draft', tone: 'blue' },
    rejected: { label: 'Sent back', tone: 'red' },
    open: { label: 'Awaiting City Hall', tone: 'amber' },
    judge: { label: 'Awaiting judge', tone: 'blue' },
    paid: { label: 'Paid', tone: 'green' },
    refused: { label: 'Refused', tone: 'red' },
    frozen: { label: 'Frozen', tone: 'red' },
}
export const options = (rows) => rows.map(({ job, label }) => ({ value: job, label }))
export const tone = (result) => result === 'Shortfall' ? 'red' : result === 'Surplus' ? 'green' : 'blue'
export const snapshot = ({ state, lines, rates, halves, note }) => ({ state, lines, rates, halves, note })
