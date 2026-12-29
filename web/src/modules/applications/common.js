// Shared client validation. The server validates the saved questions independently.
export const states = {
    draft: { label: 'Draft', tone: 'grey' }, open: { label: 'Open', tone: 'green' }, closed: { label: 'Closed', tone: 'grey' },
    submitted: { label: 'Submitted', tone: 'blue' }, reviewing: { label: 'Under review', tone: 'amber' },
    accepted: { label: 'Accepted', tone: 'green' }, declined: { label: 'Declined', tone: 'red' },
    withdrawn: { label: 'Withdrawn', tone: 'grey' },
}
export const questionTypes = [
    { value: 'short', label: 'Short text' }, { value: 'long', label: 'Paragraph' },
    { value: 'choice', label: 'Choose one' }, { value: 'multiple', label: 'Choose several' },
    { value: 'yesno', label: 'Yes or no' }, { value: 'number', label: 'Number' }, { value: 'date', label: 'Date' },
]
export const audiences = {
    audience: [{ value: 'everyone', label: 'Everyone' }, { value: 'jobs', label: 'Specific jobs' }, { value: 'roles', label: 'Specific roles' }],
    editors: [{ value: 'owner', label: 'Owner only' }, { value: 'department', label: 'All department editors' }, { value: 'roles', label: 'Specific roles' }],
    viewers: [{ value: 'reviewers', label: 'Reviewers only' }, { value: 'department', label: 'All response readers' }, { value: 'roles', label: 'Specific roles' }],
}
export const reasons = {
    invalid_form: 'Check the questions and access settings. A job or role may have changed.',
    invalid_answers: 'Check each answer and try again.',
    already_applied: 'You have already submitted this form. Open My applications to see its status.',
    self_review: 'Another reviewer needs to handle your application.',
    close_first: 'Close the form before deleting it.',
    stale: 'This changed while you were working. Refresh before trying again.',
    not_found: 'This is no longer available to you.',
}
export const pending = status => ['submitted', 'reviewing'].includes(status)
export const choice = kind => kind === 'choice' || kind === 'multiple'
export const optionsFrom = value => value.split(/\r?\n/).map(s => s.trim()).filter(Boolean)
export const array = value => Array.isArray(value) ? value : []
export const answerText = value => Array.isArray(value) ? value.join(', ') : typeof value === 'string' ? value : ''
export const length = value => [...value].length
const controls = /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/

export function responseError(question, value) {
    if (question.kind === 'multiple') {
        if (value == null || (Array.isArray(value) && !value.length)) return question.required ? 'Choose at least one option.' : ''
        if (!Array.isArray(value) || new Set(value).size !== value.length || value.some(v => !question.options.includes(v))) return 'Choose from the listed options.'
        return ''
    }
    if (value != null && typeof value !== 'string') return 'Enter a text answer.'
    const text = (value ?? '').trim()
    if (!text) return question.required ? 'Answer this question.' : ''
    if (controls.test(text) || (question.kind !== 'long' && /[\t\r\n]/.test(text))) return 'Remove control characters.'
    if (question.kind === 'choice' && !question.options.includes(text)) return 'Choose from the listed options.'
    if (question.kind === 'yesno' && !['Yes', 'No'].includes(text)) return 'Choose Yes or No.'
    if (question.kind === 'number' && (!/^-?\d+(\.\d+)?$/.test(text) || text.length > 16)) return 'Enter a number of up to 16 characters.'
    if (question.kind === 'date') {
        const date = new Date(text + 'T00:00:00Z')
        if (!/^\d{4}-\d{2}-\d{2}$/.test(text) || text.startsWith('0000-') || !Number.isFinite(date.getTime()) ||
            date.toISOString().slice(0, 10) !== text) return 'Enter a valid date.'
    }
    const limit = question.kind === 'long' ? 2000 : 160
    return length(text) > limit ? 'Use up to ' + limit + ' characters.' : ''
}

// A changed question, a moved field or a removed choice needs a fresh answer.
// Use only the applicant's submitted answer values. Never merge a whole receipt.
export function reusableAnswers(questions, snapshot, current) {
    const result = {}
    for (const [i, question] of questions.entries()) {
        const key = 'q' + (i + 1)
        const prior = array(snapshot).find(item => item.id === key)
        if (current[key]?.length || !prior?.answer?.length || prior.kind !== question.kind ||
            prior.label !== question.label || responseError(question, prior.answer)) continue
        result[key] = Array.isArray(prior.answer) ? [...prior.answer] : prior.answer
    }
    return result
}

// Question IDs are positional. A moved or reworded question must not inherit
// another field's answer. Even compatible answers need review if options or
// requirements changed. Keep incompatible text available only in this dialog.
export function compareForm(form, answers, next) {
    const snapshot = form.questions.map(({ kind, label }, i) => {
        const id = 'q' + (i + 1)
        return { id, kind, label, answer: answers[id] }
    })
    const kept = reusableAnswers(next.questions, snapshot, {})
    const changes = []
    for (let i = 0; i < Math.max(form.questions.length, next.questions.length); i++) {
        const before = form.questions[i], after = next.questions[i]
        const key = 'q' + (i + 1)
        const answer = answerText(answers[key])
        const retained = Object.hasOwn(kept, key)
        if (before && after && before.label === after.label && before.kind === after.kind &&
            before.required === after.required && JSON.stringify(array(before.options)) === JSON.stringify(array(after.options)) &&
            (!answer || retained)) continue
        changes.push({ number: i + 1, before, after, answer, retained })
    }
    return { form: next, answers: kept, changes }
}

// Preserve only fields actually edited here, including an intentional clear.
// An untouched field must pick up the latest review instead of overwriting it.
export function mergeReview(previous, draft, latest) {
    const merge = key => draft[key] === (previous[key] ?? '') ? latest[key] ?? '' : draft[key]
    return { message: merge('message'), note: merge('note') }
}

export function definitionErrors(form, choices) {
    const errors = {}
    const valid = (v, max) => typeof v === 'string' && v.trim() && length(v.trim()) <= max && !controls.test(v) && !/[\t\r\n]/.test(v)
    if (!valid(form.title, 100)) errors.title = 'Enter a title of up to 100 characters.'
    if (typeof form.description !== 'string' || length(form.description) > 1000 || controls.test(form.description)) {
        errors.description = 'Use up to 1,000 characters.'
    }
    if (!array(form.questions).length || form.questions.length > 20) errors.questions = 'Add between 1 and 20 questions.'
    array(form.questions).forEach((q, i) => {
        if (!valid(q?.label, 160) || !questionTypes.some(type => type.value === q.kind) || typeof q.required !== 'boolean') {
            errors['label' + i] = 'Enter a question of up to 160 characters.'
        }
        if (choice(q?.kind)) {
            const values = array(q.options)
            if (values.length < 2 || values.length > 12 || !values.every(v => valid(v, 100)) ||
                new Set(values.map(v => v.trim().toLowerCase())).size !== values.length) {
                errors['options' + i] = 'Enter 2 to 12 different options, up to 100 characters each.'
            }
        }
    })
    for (const name of Object.keys(audiences)) {
        const rule = form[name]
        if (!rule || !audiences[name].some(item => item.value === rule.mode)) {
            errors[name] = 'Choose an access setting.'
            continue
        }
        if (['roles', 'jobs'].includes(rule.mode)) {
            const values = array(rule.ids)
            const permitted = array(choices[rule.mode]).filter(item => name === 'audience' || item.department === form.department)
            if (!values.length || values.length > 64 || new Set(values).size !== values.length ||
                !values.every(id => permitted.some(item => item.id === id))) errors[name] = 'Choose at least one available job or role, up to 64.'
        }
    }
    return errors
}
