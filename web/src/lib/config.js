// config/shared.lua as the page sees it, filled from the client's getConfig on start. Defaults match it.
export const config = {
    statuses: [
        { value: 'available', label: 'Available', tone: 'green' },
        { value: 'busy', label: 'Busy', tone: 'amber' },
        { value: 'enroute', label: 'En route', tone: 'amber' },
        { value: 'onscene', label: 'On scene', tone: 'blue' },
        { value: 'offduty', label: 'Off duty', tone: 'grey' },
    ],
    clock: '24h',
    dateOrder: 'dmy',
    callsignLength: 12,
}

export function setConfig(next) {
    if (!next) return
    for (const key of Object.keys(config)) if (next[key] !== undefined) config[key] = next[key]
}
