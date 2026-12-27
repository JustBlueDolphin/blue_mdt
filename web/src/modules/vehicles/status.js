const tone = {
    registered: 'blue', active: 'blue', open: 'red', stolen: 'red', scratched: 'red', failed: 'red',
    released: 'green', recovered: 'green', needs_review: 'amber', pending: 'amber', releasing: 'amber',
    stolen_pending: 'amber', recovered_pending: 'amber',
}
export function status(value) {
    if (!value) return null
    return { label: value[0].toUpperCase() + value.slice(1).replaceAll('_', ' '), tone: tone[value] ?? 'grey' }
}
