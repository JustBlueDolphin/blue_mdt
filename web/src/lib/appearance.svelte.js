import { storage } from './storage.js'

export const surfaces = [['charcoal', 'Charcoal'], ['navy', 'Navy'], ['light', 'Light']]
export const inks = [['#ffbf47', 'Amber'], ['#2169ec', 'Blue'], ['#07594f', 'Teal'], ['#b9abff', 'Lilac'], ['#c65741', 'Brick'], ['#3db897', 'Jade']]
export const defaults = { tone: 'charcoal', colour: '#ffbf47' }
const key = 'blue_mdt.appearance'
function read() {
    try {
        const prefs = JSON.parse(storage.getItem(key))
        if (surfaces.some(([id]) => id === prefs?.tone) && /^#[0-9a-f]{6}$/i.test(prefs?.colour))
            return { tone: prefs.tone, colour: prefs.colour }
    } catch { /* Storage is optional. */ }
    return { ...defaults }
}

export const appearance = $state(read())
export function saveAppearance() {
    try {
        storage.setItem(key, JSON.stringify({ tone: appearance.tone, colour: appearance.colour }))
    } catch { /* Keep the selected colours in memory if storage is unavailable. */ }
}

const rgb = hex => [1,3,5].map(i => parseInt(hex.slice(i,i+2),16))
const lum = hex => rgb(hex).reduce((n,v,i) => n + [0.2126,0.7152,0.0722][i] * (v < 11 ? v/3294.6 : ((v/255 + .055)/1.055)**2.4),0)
const mix = (hex,end,by) => '#' + rgb(hex).map((v,i)=>Math.round(v*(1-by)+rgb(end)[i]*by).toString(16).padStart(2,'0')).join('')
// Keep text and small icons readable even when the user chooses an extreme colour.
function readable(ink, base, end, target) {
    const b = lum(base)
    for (let n=0;n<=20;n++) {
        const candidate = mix(ink,end,n/20)
        const c = lum(candidate)
        if ((Math.max(c,b)+.05)/(Math.min(c,b)+.05) >= target) return candidate
    }
    return end
}
export function paint(tone, colour) {
    const root = document.documentElement
    root.dataset.tone = tone
    const light = tone === 'light'
    const ink = lum(colour) > .179 ? '#000000' : '#ffffff'
    const ground = light ? '#e3edef' : '#263649'
    const toward = light ? '#081620' : '#ffffff'
    const text = readable(colour,ground,toward,5.8)
    const signal = readable(colour,ground,toward,3.1)
    const mast = readable(mix(colour,'#081d2a',.42),'#ffffff','#081d2a',7)
    for (const [v, value] of Object.entries({
        'accent':colour, 'accent-light':text, 'accent-hover':mix(colour, ink==='#ffffff' ? '#000000' : '#ffffff', .115),
        'action-ink':ink, 'mast':light ? mast : 'var(--rail)', 'accent-mark':signal,
        'accent-8':colour+'14', 'accent-15':colour+'26', 'accent-25':colour+'40','accent-40':colour+'66',
    })) root.style.setProperty('--'+v, value)
}
