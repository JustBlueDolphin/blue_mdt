<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Select from '$lib/components/Select.svelte'
    import Field from '$lib/components/Field.svelte'
    import { answerText, pending, reasons, states } from './common.js'

    let { response, department = null, onclose, onsaved } = $props()
    const start = untrack(() => ({ message: response.message ?? '', note: response.note ?? '' }))
    let message = $state(start.message)
    let note = $state(start.note)
    let status = $state('reviewing')
    let busy = $state(false)
    let error = $state('')
    const actions = ['reviewing', 'accepted', 'declined'].map(value => ({ value, label: states[value].label }))
    const dirty = $derived(message !== start.message || note !== start.note || status !== 'reviewing')
    export async function close() {
        if (busy) return
        if (dirty && !await confirm({ title: 'Discard review?', body: 'Your changes have not been saved.', confirm: 'Discard', danger: true })) return
        onclose()
    }
    async function save(withdraw = false) {
        if (busy) return
        if (withdraw) {
            if (!await confirm({ title: 'Withdraw application?', body: 'The department will no longer see your answers. You can reapply while the form is open.', confirm: 'Withdraw', danger: true })) return
        } else if (status !== 'reviewing') {
            const verb = status === 'accepted' ? 'Accept' : 'Decline'
            if (!await confirm({ title: verb + ' application?', body: 'This decision is final. The applicant can see the status and message in My applications.', confirm: verb, danger: status === 'declined' })) return
        }
        busy = true
        error = ''
        try {
            const target = { form: response.form, id: response.id, version: response.version }
            if (withdraw) await call('applications.withdraw', target)
            else await call('applications.review', { ...target, department, message, note, status })
            toast(withdraw ? 'Application withdrawn' : 'Review saved', 'success')
            onsaved()
        } catch (err) {
            error = reasons[err.code] ?? errorText(err)
        } finally { busy = false }
    }
</script>

<Modal title={response.title} width={670} draftKey={false} onclose={close}>
    <div class="flex flex-wrap items-center gap-2 text-sm">
        <Badge status={states[response.status]} />
        <span class="text-muted">Submitted {dateTime(response.submittedAt)}</span>
        <span class="ml-auto text-muted">Application #{response.id}</span>
    </div>
    {#if response.applicant}
        <h3 class="text-base font-semibold wrap-anywhere">{response.applicant} <span class="text-sm font-normal text-muted">{response.citizenid}</span></h3>
    {/if}
    {#if response.message && !response.canReview}
        <div class="rounded-box-sm bg-well p-3">
            <p class="label">Message from the department</p>
            <p class="mt-1 whitespace-pre-wrap text-sm wrap-anywhere">{response.message}</p>
        </div>
    {/if}
    <dl class="flex flex-col gap-3">
        {#each response.answers as item}
            <div class="min-w-0">
                <dt class="text-sm font-semibold wrap-anywhere">{item.label}</dt>
                <dd class="mt-1 whitespace-pre-wrap text-sm text-muted wrap-anywhere">{answerText(item.answer) || 'No answer'}</dd>
            </div>
        {/each}
    </dl>
    {#if response.canReview}
        <div class="mt-1 flex flex-col gap-3 border-t border-line pt-3">
            <Select label="Review status" bind:value={status} options={actions} />
            <Field label="Message to the applicant" hint="Visible to the applicant when you save.">
                <textarea rows="3" maxlength="1000" bind:value={message} class="w-full px-3 py-2 text-sm"></textarea>
            </Field>
            <Field label="Private reviewer note" hint="Only authorised reviewers can read this note.">
                <textarea rows="3" maxlength="1000" bind:value={note} class="w-full px-3 py-2 text-sm"></textarea>
            </Field>
        </div>
    {:else if response.note}
        <div class="border-t border-line pt-3">
            <p class="label">Private reviewer note</p>
            <p class="mt-1 whitespace-pre-wrap text-sm wrap-anywhere">{response.note}</p>
        </div>
    {/if}
    {#snippet footer()}
        <div class="flex w-full flex-wrap items-center justify-end gap-2">
            {#if error}<p class="mr-auto min-w-48 flex-1 text-sm text-danger" role="alert">{error}</p>{/if}
            <Button variant="subtle" onclick={close}>Close</Button>
            {#if !department && pending(response.status)}
                <Button onclick={() => save(true)}>{busy ? 'Withdrawing…' : 'Withdraw'}</Button>
            {:else if response.canReview}
                <Button variant="accent" onclick={() => save(false)}>{busy ? 'Saving…' : 'Save review'}</Button>
            {/if}
        </div>
    {/snippet}
</Modal>
