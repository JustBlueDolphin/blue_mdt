import { dateTime } from '$lib/format.js'
export function seconds(value) {
    if (typeof value === 'number') return value > 1e12 ? value / 1000 : value
    if (typeof value !== 'string' || !value.trim()) return null
    const number = Number(value)
    if (Number.isFinite(number)) return seconds(number)
    const parsed = Date.parse(value.replace(' ', 'T'))
    return Number.isFinite(parsed) ? parsed / 1000 : null
}
export function vehicleDateTime(value) {
    const time = seconds(value)
    return time === null || !Number.isFinite(time) ? 'Unknown date' : dateTime(time)
}
