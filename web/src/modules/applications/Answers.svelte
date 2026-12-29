<script>
    import { tick } from 'svelte'
    import { array, responseError, reusableAnswers } from './common.js'

    let { questions, answers = $bindable({}), disabled = false } = $props()
    const uid = $props.id()
    let errors = $state({})
    let root = $state()

    function choose(key, value, checked) {
        const selected = array(answers[key])
        answers[key] = checked ? [...selected, value] : selected.filter(v => v !== value)
        delete errors[key]
    }

    function blur(event, key, question) {
        if (event.currentTarget.contains(event.relatedTarget)) return
        errors[key] = responseError(question, answers[key])
    }

    export function reuse(snapshot) {
        const values = reusableAnswers(questions, snapshot, answers)
        for (const [key, value] of Object.entries(values)) {
            answers[key] = value
            delete errors[key]
        }
        return Object.keys(values).length
    }

    export async function validate() {
        const found = {}
        questions.forEach((question, i) => {
            const key = 'q' + (i + 1)
            const error = responseError(question, answers[key])
            if (error) found[key] = error
        })
        if (!Object.keys(found).length) return true
        const key = Object.keys(found)[0]
        root.querySelector('[data-answer="' + key + '"]')?.focus()
        await tick()
        errors = found
        return false
    }
</script>

<div class="flex flex-col" bind:this={root}>
    {#each questions as question, i}
        {@const key = 'q' + (i + 1)}
        {@const id = uid + '-' + key}
        {@const hint = errors[key] ? id + '-error' : undefined}
        <fieldset class="min-w-0" {disabled} onfocusout={event => blur(event, key, question)}>
            <legend class="mb-2 text-sm font-semibold wrap-anywhere">
                {i + 1}. {question.label}
                <span class="text-xs font-normal text-muted">{question.required ? '(required)' : '(optional)'}</span>
            </legend>
            {#if question.kind === 'multiple'}
                <div class="grid gap-2">
                    {#each array(question.options) as value}
                        <label class="flex cursor-pointer items-center gap-2 text-sm wrap-anywhere">
                            <input type="checkbox" data-answer={key} checked={array(answers[key]).includes(value)}
                                aria-invalid={!!errors[key]} aria-describedby={hint}
                                onchange={e => choose(key, value, e.currentTarget.checked)} />
                            {value}
                        </label>
                    {/each}
                </div>
            {:else if question.kind === 'choice' || question.kind === 'yesno'}
                <select class="h-10 w-full px-3 text-sm" aria-label={question.label} data-answer={key}
                    aria-invalid={!!errors[key]} aria-describedby={hint} required={question.required}
                    value={answers[key] ?? ''} onchange={e => { answers[key] = e.currentTarget.value; delete errors[key] }}>
                    <option value="">Choose an option</option>
                    {#each question.kind === 'yesno' ? ['Yes', 'No'] : array(question.options) as option}
                        <option value={option}>{option}</option>
                    {/each}
                </select>
            {:else if question.kind === 'long'}
                <textarea class="min-h-24 w-full px-3 py-2 text-sm" maxlength="2000" rows="4" data-answer={key}
                    aria-label={question.label} required={question.required} aria-invalid={!!errors[key]} aria-describedby={hint}
                    oninput={() => delete errors[key]} bind:value={answers[key]}></textarea>
            {:else if question.kind === 'date'}
                <input type="date" class="h-10 w-full px-3 text-sm" data-answer={key} aria-label={question.label}
                    required={question.required} aria-invalid={!!errors[key]} aria-describedby={hint}
                    oninput={() => delete errors[key]} bind:value={answers[key]} />
            {:else}
                <input type="text" class="h-10 w-full px-3 text-sm" data-answer={key} aria-label={question.label}
                    inputmode={question.kind === 'number' ? 'decimal' : 'text'} maxlength={question.kind === 'number' ? 16 : 160}
                    required={question.required} aria-invalid={!!errors[key]} aria-describedby={hint}
                    oninput={() => delete errors[key]} bind:value={answers[key]} />
            {/if}
            <!-- Reserve the space between questions so validation never shifts the next click. -->
            <div class="min-h-6 pt-1">
                {#if errors[key]}<p class="text-sm text-danger" id={hint} role="alert">{errors[key]}</p>{/if}
            </div>
        </fieldset>
    {/each}
</div>
