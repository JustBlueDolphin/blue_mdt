<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Answers from './Answers.svelte'
    import { reasons } from './common.js'

    let { form, onclose, onsaved } = $props()
    let answers = $state({})
    let fields = $state()
    let sending = $state(false)
    let copying = $state(false)
    let reused = $state(null)
    let error = $state('')
    async function reuse() {
        if (copying || sending) return
        copying = true
        error = ''
        try {
            const previous = await call('applications.receipt', { id: form.receipt })
            if (previous.form !== form.id || previous.id !== form.receipt ||
                previous.status !== 'withdrawn' || previous.version !== form.previous) {
                error = reasons.stale
                return
            }
            reused = fields?.reuse(previous.answers)
        } catch (err) {
            error = reasons[err.code] ?? errorText(err)
        } finally { copying = false }
    }
    export async function close() {
        if (sending) return
        if (Object.values(answers).some(value => value?.length) && !await confirm({ title: 'Discard answers?', body: 'Your answers have not been submitted.', confirm: 'Discard', danger: true })) return
        onclose()
    }
    async function submit() {
        if (sending || copying || !await fields.validate()) return
        sending = true
        error = ''
        try {
            const result = await call('applications.submit', {
                id: form.id, version: form.version, previous: form.previous, answers: $state.snapshot(answers),
            })
            toast('Application submitted', 'success')
            onsaved(result)
        } catch (err) {
            error = reasons[err.code] ?? errorText(err)
        } finally { sending = false }
    }
</script>

<Modal title={form.title} width={660} draftKey={false} onclose={close}>
    <div class="sub"><Dept of={form.department} /><span>{form.department.name}</span></div>
    {#if form.description}<p class="whitespace-pre-wrap text-sm wrap-anywhere">{form.description}</p>{/if}
    <p class="text-sm text-muted">Your character’s name and citizen ID go to authorised staff with these answers.</p>
    {#if form.status === 'withdrawn' && form.receipt}
        <div class="flex flex-wrap items-center gap-2 rounded-box-sm bg-well p-3 text-[13px] text-muted" role="status">
            {#if reused === null}
                <Button size="sm" onclick={reuse}>{copying ? 'Checking…' : 'Reuse earlier answers'}</Button>
                <span>Only blank, matching questions will be filled.</span>
            {:else if reused}
                <span>Reused {reused} {reused === 1 ? 'answer' : 'answers'}. Check each one before submitting.</span>
            {:else}
                <span>No blank questions match your earlier answers.</span>
            {/if}
        </div>
    {/if}
    <Answers bind:this={fields} questions={form.questions} bind:answers />
    {#snippet footer()}
        <div class="flex w-full flex-wrap items-center justify-end gap-2">
            {#if error}<p class="mr-auto min-w-48 flex-1 text-sm text-danger" role="alert">{error}</p>{/if}
            <Button variant="subtle" onclick={close}>Cancel</Button>
            <Button variant="accent" onclick={submit}>{sending ? 'Submitting…' : 'Submit application'}</Button>
        </div>
    {/snippet}
</Modal>
