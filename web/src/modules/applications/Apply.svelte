<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Answers from './Answers.svelte'
    import { array, compareForm, questionTypes, reasons } from './common.js'

    let { form: initial, onclose, onsaved } = $props()
    let form = $state.raw(untrack(() => initial))
    let answers = $state({})
    let fields = $state()
    let sending = $state(false)
    let copying = $state(false)
    let reused = $state(null)
    let error = $state('')
    let stale = $state(false)
    let loading = $state(false)
    let comparison = $state.raw(null)
    let earlier = $state.raw([])
    let notice = $state('')
    const busy = $derived(sending || copying || loading)

    function reveal(node) { node.scrollIntoView({ block: 'nearest' }) }
    function failure(err) {
        notice = ''
        if (['stale', 'not_found', 'already_applied'].includes(err.code)) stale = true
        error = err.code === 'stale' ? 'The form or your application changed. Reload to check your answers.'
            : err.code === 'not_found' ? 'This form has closed or is no longer available to you.'
            : reasons[err.code] ?? errorText(err)
    }
    function useRevision(revision) {
        earlier = [...earlier, ...revision.changes.filter(c => c.answer && !c.retained)]
        form = revision.form
        answers = revision.answers
        comparison = null
        reused = null
        stale = false
        error = ''
        const count = Object.keys(answers).length
        notice = 'Form reloaded. Kept ' + count + (count === 1 ? ' answer.' : ' answers.') + ' Check the form before submitting.'
    }
    async function reload() {
        if (busy || !stale) return
        loading = true
        error = ''
        try {
            const next = await call('applications.form', { id: form.id })
            if (next.id !== form.id || next.department.id !== form.department.id) return failure({ code: 'not_found' })
            if (next.receipt && next.status !== 'withdrawn') return failure({ code: 'already_applied' })
            const revision = compareForm(form, $state.snapshot(answers), next)
            if (revision.changes.length || next.previous !== form.previous) comparison = revision
            else useRevision(revision)
        } catch (err) {
            failure(err)
        } finally { loading = false }
    }

    async function reuse() {
        if (busy || stale) return
        copying = true
        error = ''
        try {
            const previous = await call('applications.receipt', { id: form.receipt })
            if (previous.form !== form.id || previous.id !== form.receipt ||
                previous.status !== 'withdrawn' || previous.version !== form.previous) {
                return failure({ code: 'stale' })
            }
            reused = fields?.reuse(previous.answers)
        } catch (err) {
            failure(err)
        } finally { copying = false }
    }
    export async function close() {
        if (busy) return
        if ((earlier.length || Object.values(answers).some(value => value?.length)) && !await confirm({ title: 'Discard answers?', body: 'Your answers have not been submitted.', confirm: 'Discard', danger: true })) return
        onclose()
    }
    async function submit() {
        if (busy || stale || !await fields.validate()) return
        sending = true
        error = ''
        try {
            const result = await call('applications.submit', {
                id: form.id, version: form.version, previous: form.previous, answers: $state.snapshot(answers),
            })
            toast('Application submitted', 'success')
            onsaved(result)
        } catch (err) {
            failure(err)
        } finally { sending = false }
    }
</script>

{#snippet question(q)}
    {q.label} · {questionTypes.find(type => type.value === q.kind)?.label} · {q.required ? 'Required' : 'Optional'}
    {#if array(q.options).length}<span class="block">{q.options.join(' · ')}</span>{/if}
{/snippet}

<Modal title={comparison?.form.title ?? form.title} width={660} draftKey={false} onclose={close}>
    <div class="sub"><Dept of={form.department} /><span>{form.department.name}</span></div>
    {#if comparison}
        <h3 class="font-semibold" use:reveal>Compare changes</h3>
        {#if comparison.form.description}<p class="whitespace-pre-wrap text-sm wrap-anywhere">{comparison.form.description}</p>{/if}
        {#if comparison.form.previous !== form.previous}
            <p class="text-sm">Your previous application changed. Submitting again will replace the withdrawn application.</p>
        {/if}
        {#each comparison.changes as item}
            <section class="rounded-box-sm bg-well p-3 text-sm wrap-anywhere">
                <h4 class="font-semibold">Question {item.number}</h4>
                {#if item.before}<p class="text-muted">Previous · {@render question(item.before)}</p>{/if}
                {#if item.after}<p>Revised · {@render question(item.after)}</p>{:else}<p>Question removed</p>{/if}
                {#if item.answer}
                    <p class="mt-2 whitespace-pre-wrap">{item.retained ? 'Answer kept' : 'For reference only'} · {item.answer}</p>
                {/if}
            </section>
        {/each}
        <p class="text-sm">Matching answers will carry over. You can still read other answers in this window. Nothing will be submitted yet.</p>
    {:else}
        {#if notice}<p class="text-sm" role="status" use:reveal>{notice}</p>{/if}
        {#if form.description}<p class="whitespace-pre-wrap text-sm wrap-anywhere">{form.description}</p>{/if}
        <p class="text-sm text-muted">Your character’s name and citizen ID go to authorised staff with these answers.</p>
        {#if form.status === 'withdrawn' && form.receipt}
            <div class="flex flex-wrap items-center gap-2 rounded-box-sm bg-well p-3 text-[13px] text-muted" role="status">
                {#if reused === null}
                    <Button size="sm" disabled={busy || stale} onclick={reuse}>{copying ? 'Checking…' : 'Reuse earlier answers'}</Button>
                    <span>Only blank, matching questions will be filled.</span>
                {:else if reused}
                    <span>Reused {reused} {reused === 1 ? 'answer' : 'answers'}. Check each one before submitting.</span>
                {:else}
                    <span>No blank questions match your earlier answers.</span>
                {/if}
            </div>
        {/if}
        {#if earlier.length}
            <details class="rounded-box-sm bg-well p-3 text-sm wrap-anywhere">
                <summary class="cursor-pointer">Earlier answers for reference only ({earlier.length})</summary>
                {#each earlier as item}
                    <p class="mt-2 font-semibold">{item.before.label}</p>
                    <p class="whitespace-pre-wrap">{item.answer}</p>
                {/each}
            </details>
        {/if}
        {#key form.version}
            <Answers bind:this={fields} questions={form.questions} bind:answers disabled={busy} />
        {/key}
    {/if}
    {#snippet footer()}
        <div class="flex w-full flex-wrap items-center justify-end gap-2">
            {#if error}<p class="mr-auto min-w-48 flex-1 text-sm text-danger" role="alert">{error}</p>{/if}
            {#if comparison}
                <Button variant="subtle" onclick={() => comparison = null}>Back to answers</Button>
                <Button variant="accent" onclick={() => useRevision(comparison)}>Use revised form</Button>
            {:else}
                <Button variant="subtle" disabled={busy} onclick={close}>Cancel</Button>
                {#if stale}
                    <Button variant="accent" disabled={busy} onclick={reload}>{loading ? 'Reloading…' : 'Reload and compare'}</Button>
                {:else}
                    <Button variant="accent" disabled={busy} onclick={submit}>{sending ? 'Submitting…' : 'Submit application'}</Button>
                {/if}
            {/if}
        </div>
    {/snippet}
</Modal>
