// Made with AI. Only render known registry fields; never dump opaque provider payloads.
function fields(event) {
    let data = event.data || {}
    if (typeof data === 'string') { try { data = JSON.parse(data) } catch { data = {} } }
    return data && typeof data === 'object' ? data : {}
}
const money = (value) => `$${Number(value).toLocaleString('en-US')}`
const isAmount = (value) => value != null && value !== '' && Number.isFinite(Number(value))

export function historyText(event) {
    const data = fields(event)
    const labels = { registered: 'Vehicle registered', sold: 'Vehicle sold', transfer: 'Ownership transferred', impounded: 'Vehicle impounded', released: 'Vehicle released', papers_issued: 'Registration papers issued', plate_change: 'Registration plate changed', stolen_reported: 'Vehicle reported stolen', recovered: 'Vehicle recovered', scratched: 'VIN tampering recorded', scrapped: 'Vehicle scrapped' }
    const name = event.event || event.event_type
    let text = labels[name] || 'Registry event'
    if (name === 'sold') {
        if (data.via === 'dealer') text = 'Dealer sale'
        if (data.via === 'usedvehicles' || data.via === 'private') text = 'Private sale'
        if (data.dealer) text += ` through ${data.dealer}`
        else if (data.lot) text += ` at ${data.lot}`
        if (isAmount(data.price)) text += ` for ${money(data.price)}`
    }
    if (name === 'transfer') {
        if (data.via === 'dealer') text += ' (dealer sale)'
        if (data.via === 'sync') text += ' (registry update)'
    }
    if (name === 'impounded') {
        if (data.lot) text += ` at ${data.lot}`
        if (data.by) text += ` by ${data.by}`
        if (data.reason) text += `: ${data.reason}`
    }
    if (name === 'released') {
        if (data.by === 'owner') text = `Collected by the owner${data.lot ? ` from ${data.lot}` : ''}${isAmount(data.fee) ? ` for ${money(data.fee)}` : ''}`
        else if (data.to) text = `Released by lot staff to ${data.to}`
    }
    if (name === 'recovered' && data.restamp) text = 'VIN restamped by an administrator'
    return text
}

// The buyer of a sale or transfer, a citizenid shown as a person chip.
export function historyBuyer(event) {
    const name = event.event || event.event_type
    const to = fields(event).to
    return (name === 'sold' || name === 'transfer') && typeof to === 'string' && to ? to : null
}
