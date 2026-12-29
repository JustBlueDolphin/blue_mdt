// Dates, relative times and unit statuses. Clock and date order come from config/shared.lua.
import { config } from './config.js'

const pad = (n) => String(n).padStart(2, '0')

/** Unix seconds -> date in the server's order. */
export function date(seconds) {
    if (!seconds) return '—'
    const d = new Date(seconds * 1000)
    const [day, month, year] = [pad(d.getDate()), pad(d.getMonth() + 1), d.getFullYear()]
    if (config.dateOrder === 'mdy') return `${month}/${day}/${year}`
    if (config.dateOrder === 'ymd') return `${year}-${month}-${day}`
    return `${day}/${month}/${year}`
}

export function time(seconds) {
    if (!seconds) return '—'
    const d = new Date(seconds * 1000)
    if (config.clock === '12h') return `${d.getHours() % 12 || 12}:${pad(d.getMinutes())} ${d.getHours() < 12 ? 'AM' : 'PM'}`
    return `${pad(d.getHours())}:${pad(d.getMinutes())}`
}

export const dateTime = (seconds) => (seconds ? `${date(seconds)} ${time(seconds)}` : '—')

/** Unix seconds -> the value of an <input type="datetime-local">. */
export function toLocalInput(seconds) {
    if (!seconds) return ''
    const d = new Date(seconds * 1000)
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`
}

/** "3m ago", "2h ago", or the date for older times. */
export function ago(seconds) {
    if (!seconds) return 'never'
    const diff = Math.max(0, Date.now() / 1000 - seconds)
    if (diff < 60) return 'just now'
    if (diff < 3600) return `${Math.floor(diff / 60)}m ago`
    if (diff < 86400) return `${Math.floor(diff / 3600)}h ago`
    if (diff < 86400 * 7) return `${Math.floor(diff / 86400)}d ago`
    return date(seconds)
}

export const money = (n) => '$' + Number(n ?? 0).toLocaleString('en-US')
export const quantity = (n, unit) => `${n ?? 0} ${unit}${Number(n) === 1 ? '' : 's'}`

/** Why a typed number would be refused by the server, or null when it fits. */
export const limit = (value, min, max) => (Number.isInteger(value) && value >= min && value <= max ? null : `Use ${min} to ${max.toLocaleString('en-US')}.`)

export const status = (value) => config.statuses.find((s) => s.value === value) ?? { value, label: value ?? 'Unknown', tone: 'grey' }
