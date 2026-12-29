<script>
    import { tick, untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Field from '$lib/components/Field.svelte'
    import Select from '$lib/components/Select.svelte'
    import Answers from './Answers.svelte'
    import Rule from './Rule.svelte'
    import { array, choice, definitionErrors, optionsFrom, questionTypes, reasons } from './common.js'

    let { setup: initialSetup, onclose, onsaved } = $props()
    // Closing the dialog clears its parent state before the focused field's final blur.
    const setup = untrack(() => initialSetup)
    const original = setup.form
    const control = !original || original.can.control
    const sections = [
        { value: 'details', label: 'Details' }, { value: 'questions', label: 'Questions' },
        { value: 'access', label: 'Access' }, { value: 'preview', label: 'Preview' },
    ]
    const rules = {
        audience: { label: 'Who can respond', hint: 'Everyone includes the civilian portal. Jobs match the current job. Roles match active department memberships.' },
        editors: { label: 'Who can edit', hint: 'The owner and department admins retain access. Other editors also need the Edit forms permission.' },
        viewers: { label: 'Who can see responses', hint: 'Staff must have View responses. Department admins retain access. Only reviewers can decide or read private notes.' },
    }
    let sequence = 0
    const question = (initial = {}) => ({
        id: ++sequence, label: initial.label ?? '', kind: initial.kind ?? 'short', required: initial.required ?? true,
        options: array(initial.options).join('\n'),
    })
    const group = (initial, mode) => ({ mode: initial?.mode ?? mode, ids: [...array(initial?.ids)] })
    function draft(item) {
        return {
            title: item?.title ?? '', description: item?.description ?? '',
            audience: group(item?.audience, typeof item?.audience === 'string' ? item.audience : 'everyone'),
            editors: group(item?.editors, 'owner'), viewers: group(item?.viewers, 'reviewers'),
            questions: item ? item.questions.map(question) : [question()],
        }
    }
    let form = $state(draft(original))
    let section = $state('details')
    let saving = $state(false)
    let errors = $state({})
    let error = $state('')
    let root = $state()
    const initial = untrack(() => JSON.stringify(form))
    const changed = $derived(JSON.stringify(form) !== initial)
    const prepared = $derived({
        ...(original ? { id: original.id, version: original.version } : {}),
        department: setup.department.id, title: form.title, description: form.description,
        questions: form.questions.map(q => ({
            label: q.label, kind: q.kind, required: q.required, options: choice(q.kind) ? optionsFrom(q.options) : [],
        })),
        audience: form.audience, editors: form.editors, viewers: form.viewers,
    })
    function inspect(key) { errors[key] = definitionErrors(prepared, setup.choices)[key] }
    function clear(key) { delete errors[key] }
    function panel(key) {
        if (key === 'title' || key === 'description') return 'details'
        if (key in rules) return 'access'
        return 'questions'
    }
    async function check(target) {
        const found = definitionErrors(prepared, setup.choices)
        const key = Object.keys(found)[0]
        if (!key) {
            if (target) section = target
            return true
        }
        section = panel(key)
        await tick()
        root.querySelector('[data-field="' + key + '"]')?.focus()
        errors = found
        return false
    }
    async function template(index) {
        if (index === '' || saving) return
        if (changed && !await confirm({ title: 'Replace this draft?', body: 'The template will replace your unsaved wording, questions and access settings.', confirm: 'Replace' })) return
        form = draft(setup.templates[Number(index)])
        errors = {}
        error = ''
    }
    async function addQuestion() {
        if (form.questions.length >= 20) return
        form.questions.push(question())
        await tick()
        root.querySelector('[data-field="label' + (form.questions.length - 1) + '"]')?.focus()
    }
    function move(index, delta) {
        const [value] = form.questions.splice(index, 1)
        form.questions.splice(index + delta, 0, value)
        errors = {}
    }
    async function remove(index) {
        if (form.questions[index].label && !await confirm({ title: 'Remove question?', body: 'Past responses will keep the original question.', confirm: 'Remove', danger: true })) return
        form.questions.splice(index, 1)
        errors = {}
    }
    export async function close() {
        if (saving) return
        if (changed && !await confirm({ title: 'Discard form changes?', body: 'You have unsaved changes to this form.', confirm: 'Discard', danger: true })) return
        onclose()
    }
    async function save() {
        if (saving || !await check()) return
        saving = true
        error = ''
        try {
            const data = await call('applications.save', $state.snapshot(prepared))
            toast(original ? 'Form saved' : 'Draft saved. Open the form when ready.', 'success')
            onsaved(data)
        } catch (err) {
            error = reasons[err.code] ?? errorText(err)
        } finally { saving = false }
    }
</script>

<Modal title={original ? 'Edit form' : 'New form'} width={780} draftKey={false} onclose={close}>
    <div class="flex flex-wrap items-center justify-between gap-2">
        <Chips options={sections} value={section} all={null} onchange={value => value === 'preview' ? check(value) : section = value} />
        <Dept of={setup.department} />
    </div>
    <div bind:this={root} class="flex flex-col gap-4">
        {#if section === 'details'}
            {#if !original}
                <Field label="Start with a template" hint="Leave blank to write your own questions.">
                    <select class="h-10 min-w-0 px-3 text-sm" onchange={e => { template(e.currentTarget.value); e.currentTarget.value = '' }}>
                        <option value="">Choose a template</option>
                        {#each array(setup.templates) as item, i}
                            <option value={i}>{item.name}</option>
                        {/each}
                    </select>
                </Field>
            {/if}
            <Field label="Form title (required)" error={errors.title}>
                <input class="h-10 min-w-0 px-3 text-sm" required maxlength="100" bind:value={form.title} data-field="title"
                    aria-invalid={!!errors.title} onfocus={() => clear('title')} oninput={() => clear('title')} onblur={() => inspect('title')} />
            </Field>
            <Field label="Instructions for applicants" error={errors.description} hint="Explain what to include and who will contact the applicant.">
                <textarea rows="4" maxlength="1000" class="w-full px-3 py-2 text-sm" bind:value={form.description} data-field="description"
                    aria-invalid={!!errors.description} onfocus={() => clear('description')} oninput={() => clear('description')} onblur={() => inspect('description')}></textarea>
            </Field>
            <div class="flex flex-wrap items-center justify-between gap-2 text-sm text-muted">
                <span>{form.questions.length} of 20 questions</span>
                <Button size="sm" variant="subtle" onclick={() => section = 'questions'}>Edit questions</Button>
            </div>
        {:else if section === 'questions'}
            {#each form.questions as item, i (item.id)}
                <section class="flex flex-col gap-3 rounded-box-sm bg-well p-4" aria-label={'Question ' + (i + 1)}>
                    <div class="flex flex-wrap items-center gap-2">
                        <h3 class="mr-auto text-sm font-semibold">Question {i + 1}</h3>
                        <label class="mr-1 flex cursor-pointer items-center gap-2 text-sm"><input type="checkbox" bind:checked={item.required} />Required</label>
                        <button class="top-button" disabled={i === 0} aria-label={'Move question ' + (i + 1) + ' up'} onclick={() => move(i, -1)}><span class="rotate-180"><Icon name="down" /></span></button>
                        <button class="top-button" disabled={i + 1 === form.questions.length} aria-label={'Move question ' + (i + 1) + ' down'} onclick={() => move(i, 1)}><Icon name="down" /></button>
                        <button class="top-button" disabled={form.questions.length === 1} aria-label={'Remove question ' + (i + 1)} onclick={() => remove(i)}><Icon name="trash" /></button>
                    </div>
                    <div class="flex flex-wrap gap-3">
                        <Field class="min-w-52 flex-1" label="Question (required)" error={errors['label' + i]}>
                            <input class="h-9 min-w-0 px-3 text-sm" maxlength="160" required bind:value={item.label} data-field={'label' + i}
                                aria-invalid={!!errors['label' + i]} onfocus={() => clear('label' + i)}
                                oninput={() => clear('label' + i)} onblur={() => inspect('label' + i)} />
                        </Field>
                        <Select class="w-44" label="Answer type" options={questionTypes} bind:value={item.kind} onchange={() => clear('options' + i)} />
                    </div>
                    {#if choice(item.kind)}
                        <Field label="Options (required)" hint="One per line. Choose 2 to 12 options." error={errors['options' + i]}>
                            <textarea class="px-3 py-2 text-sm" rows="3" required bind:value={item.options} data-field={'options' + i}
                                aria-invalid={!!errors['options' + i]} onfocus={() => clear('options' + i)}
                                oninput={() => clear('options' + i)} onblur={() => inspect('options' + i)}></textarea>
                        </Field>
                    {/if}
                </section>
            {/each}
            <div class="flex items-center justify-between gap-2 text-sm text-muted">
                <span>{form.questions.length} of 20 questions</span>
                {#if form.questions.length < 20}<Button onclick={addQuestion}><Icon name="plus" size={16} />Add question</Button>{/if}
            </div>
        {:else if section === 'access'}
            {#each Object.entries(rules) as [name, rule]}
                <Rule {name} {...rule} bind:value={form[name]} choices={setup.choices} department={setup.department.id}
                    editable={name === 'audience' || control} error={errors[name]} clear={() => clear(name)} check={() => inspect(name)} />
            {/each}
            {#if !control}<p class="text-sm text-muted">Only the owner or a department admin can change editors and response access.</p>{/if}
        {:else}
            <h3 class="text-lg font-semibold wrap-anywhere">{form.title}</h3>
            {#if form.description}<p class="whitespace-pre-wrap text-sm text-muted wrap-anywhere">{form.description}</p>{/if}
            <p class="text-sm text-muted">Preview only. Entries here are not submitted.</p>
            <Answers questions={prepared.questions} />
        {/if}
    </div>
    {#snippet footer()}
        <div class="flex w-full flex-wrap items-center justify-end gap-2">
            <div class="mr-auto min-w-48 flex-1 text-[13px] text-muted">
                {#if error}<p role="alert" class="text-danger">{error}</p>
                {:else if !original}A new form stays in drafts until you open it.
                {:else if original.state === 'open'}Changes will be live. Earlier responses keep their original questions.
                {:else}Saving keeps this form {original.state === 'draft' ? 'in drafts' : 'closed'}.{/if}
            </div>
            <Button variant="subtle" onclick={close}>Cancel</Button>
            <Button variant="accent" onclick={save}>{saving ? 'Saving…' : original ? 'Save changes' : 'Save draft'}</Button>
        </div>
    {/snippet}
</Modal>
