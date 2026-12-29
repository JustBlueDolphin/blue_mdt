// A draft contains only edits made in this character's form. Never store the response, DOM or tokens.
import { toLocalInput } from './format.js'

const memory = new Map()
const mounted = new Map()
let typed // the form last typed in: a field that saves when it is left has lost the focus by then
const rootSelector = '[role="dialog"], [data-mdt-page]'
const writes = /\.(?:create|save|update|file|issue|schedule|submit|add|edit|set|post|review|release|treat|register|request|cast|reply|apply|transfer|sign|decide|resolve|deposit|collect|advance|vote|order|paper|withdraw|stay|hold|attach|link|custody|acknowledge|grant|license|lookup|observe|locate|impound)/i

export function readFields(key) {
    if (memory.has(key)) return memory.get(key)
    try {
        const saved = JSON.parse(localStorage.getItem(key))
        if (Array.isArray(saved)) return new Map(saved)
    } catch { /* No disk storage. */ }
    return new Map()
}

export function writeFields(key, fields) {
    if (fields.size) memory.set(key, fields)
    else memory.delete(key)
    try {
        if (fields.size) localStorage.setItem(key, JSON.stringify([...fields]))
        else localStorage.removeItem(key)
        return true
    } catch { return false }
}

// Only a confirmed write containing the submitted value can retire it. Keep later typing.
export function submitted(fields, data) {
    const sent = new Set()
    function collect(value) {
        if (Array.isArray(value)) value.forEach(collect)
        else if (value && typeof value === 'object') Object.values(value).forEach(collect)
        else if (value != null) {
            sent.add(String(value).trim().toLowerCase())
            if (typeof value === 'number') sent.add(toLocalInput(value).toLowerCase())
        }
    }
    collect(data)
    const has = value => sent.has(value.trim().toLowerCase())
    // Pages send dates, amounts and choices in another form than the field holds. They go with the rest of their form.
    const same = [...fields.values()].some(has)
    const copy = [...fields].filter(([id, value]) => has(value) || same && /^(date|time|number|select)/.test(id))
    return () => {
        for (const [id, value] of copy) if (fields.get(id) === value) fields.delete(id)
    }
}

export function beforeWrite(name, data) {
    if (!writes.test(name) || name === 'layout.save' || name.startsWith('docs.') || typeof document === 'undefined') return
    const current = mounted.get(document.activeElement?.closest(rootSelector)) ?? mounted.get(typed)
    return current?.submit(data)
}

function controls(root) {
    const keys = new Map(), counts = new Map()
    // Next to a list, loose fields are its filters. Only a real form there holds something to send.
    const filters = root.matches('[data-mdt-page]') && root.querySelector('[data-mdt-list]')
    for (const el of root.querySelectorAll('input,textarea,select')) {
        if (el.closest(rootSelector) !== root || el.closest('.search,[data-no-draft]') || filters && !el.closest('form') ||
            (el.type === 'checkbox' && !el.hasAttribute('data-draft')) ||
            ['search', 'hidden', 'password', 'file', 'radio', 'button', 'submit', 'range', 'color'].includes(el.type)) continue
        const label = el.name || el.closest('label')?.querySelector('.label')?.textContent || el.placeholder || el.getAttribute('aria-label') || ''
        if (/password|secret|token|api key/i.test(label)) continue
        const stem = [el.type, label, el.closest('[data-draft-scope]')?.dataset.draftScope ?? ''].join(':')
        const n = counts.get(stem) ?? 0
        counts.set(stem, n + 1)
        keys.set(el, stem + ':' + n)
    }
    return keys
}

const fieldValue = el => el.type === 'checkbox' ? String(el.checked) : el.value
const pairedWith = (toggle, input) => toggle.type === 'checkbox' && !!input.name && toggle.dataset.draftWith === input.name

export function watchForm(root, key, notify) {
    const fields = readFields(key)
    const touched = new WeakSet()
    let warning = false
    function refresh() {
        const available = [...controls(root)].some(([el, id]) => !el.disabled && fields.has(id) && fieldValue(el) !== fields.get(id) && !touched.has(el))
        notify(available, warning)
    }
    function persist() {
        warning = !writeFields(key, fields)
        notify(false, warning)
    }
    function remember(event) {
        const el = event.target
        if (el.closest(rootSelector) !== root || !el.matches('input,textarea,select')) return
        const inputs = controls(root)
        const id = inputs.get(el)
        if (!id) return
        // A switch changed before Restore refers to the visible text, never an unseen draft.
        if (el.type === 'checkbox' && [...inputs].some(([text, key]) =>
            pairedWith(el, text) && fields.has(key) && fields.get(key) !== fieldValue(text))) return
        typed = root
        touched.add(el)
        fields.set(id, fieldValue(el))
        // A named field may have an opt-in switch that must travel with its text.
        if (el.name) for (const [other, key] of inputs) {
            if (pairedWith(other, el)) fields.set(key, fieldValue(other))
        }
        persist()
    }
    const observer = new MutationObserver(() => { if (fields.size) refresh() })
    observer.observe(root, { childList: true, subtree: true })
    // Not 'change': it also fires when a closing dialog takes the focus away, after its draft was settled.
    root.addEventListener('input', remember, true)
    const form = {
        submit(data) {
            if (!fields.size) return
            const confirm = submitted(fields, data)
            return () => {
                if (memory.has(key) && memory.get(key) !== fields) return
                confirm()
                persist()
            }
        },
        restore() {
            // Input handlers can update related fields. Keep the original decisions throughout Restore.
            const inputs = controls(root), saved = new Map(fields)
            for (const [el, id] of inputs) {
                if (el.disabled || touched.has(el)) continue
                const paired = el.type === 'checkbox' && [...inputs].some(([text, key]) => pairedWith(el, text) && saved.has(key))
                if (!saved.has(id) && !paired) continue
                const value = saved.get(id)
                if (el.type === 'checkbox') {
                    // A missing or unrecognised decision never opts the user in.
                    el.checked = value === 'true'
                    el.dispatchEvent(new Event('input', { bubbles: true }))
                    el.dispatchEvent(new Event('change', { bubbles: true }))
                    continue
                }
                if (el.tagName === 'SELECT' && ![...el.options].some(o => o.value === value)) continue
                el.value = value
                el.dispatchEvent(new Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true }))
            }
            refresh()
        },
        discard() { fields.clear(); persist() },
        destroy() {
            observer.disconnect()
            mounted.delete(root)
            if (typed === root) typed = undefined
            root.removeEventListener('input', remember, true)
        },
    }
    mounted.set(root, form)
    refresh()
    return form
}
