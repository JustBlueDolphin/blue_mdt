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
    import { answerText, mergeReview, pending, reasons, states } from './common.js'

    let { response: initial, department = null, onclose, onsaved } = $props()
    let response = $state.raw(untrack(() => initial))
    let message = $state(untrack(() => initial.message ?? ''))
    let note = $state(untrack(() => initial.note ?? ''))
    let status = $state('reviewing')
    let busy = $state(false)
    let error = $state('')
    let stale = $state(false)
    let comparing = $state(false)
    let resubmitted = $state(false)
    const actions = ['reviewing', 'accepted', 'declined'].map(value => ({ value, label: states[value].label }))
    const dirty = $derived(department && (message !== (response.message ?? '') || note !== (response.note ?? '') || status !== 'reviewing'))
    function reveal(node) { node.scrollIntoView({ block: 'start' }) }
    function failure(err) {
        if (['no_permission', 'no_access', 'not_found', 'off_duty', 'self_review', 'session_changed'].includes(err.code)) {
            toast(reasons[err.code] ?? errorText(err), 'error')
            onclose()
            return
        }
        if (err.code === 'stale') stale = true
        error = err.code === 'stale' ? 'This application changed. Reload to check the latest review.' : reasons[err.code] ?? errorText(err)
    }
    async function reload() {
        if (busy || !stale) return
        busy = true
        error = ''
        try {
            const { form, id } = response
            const next = department ? await call('applications.response', { department, form, id })
                : await call('applications.receipt', { id })
            if (next.id !== id || next.form !== form) return failure({ code: 'not_found' })
            if (department) {
                // Only an authorised reviewer receives the note, even on a final decision.
                if (next.citizenid !== response.citizenid || (!next.canReview && (pending(next.status) || next.note == null))) {
                    return failure({ code: 'no_permission' })
                }
                const draft = mergeReview(response, { message, note }, next)
                message = draft.message
                note = draft.note
                resubmitted = next.submittedAt !== response.submittedAt || next.status === 'submitted' ||
                    JSON.stringify(next.answers) !== JSON.stringify(response.answers)
                if (resubmitted) status = 'reviewing'
                comparing = true
            }
            response = next
            stale = false
        } catch (err) {
            failure(err)
        } finally { busy = false }
    }
    async function useSaved() {
        if (dirty && !await confirm({ title: 'Discard your edits?', body: 'Use the latest saved message and private note instead.', confirm: 'Use saved review', danger: true })) return
        message = response.message ?? ''
        note = response.note ?? ''
        status = 'reviewing'
        comparing = false
    }
    export async function close() {
        if (busy) return
        if (dirty && !await confirm({ title: 'Discard review?', body: 'Your changes have not been saved.', confirm: 'Discard', danger: true })) return
        onclose()
    }
    async function save(withdraw = false) {
        if (busy || stale || comparing || (withdraw ? department || !pending(response.status) : !response.canReview)) return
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
            failure(err)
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
    {#if response.message && !response.canReview && !comparing}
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
    {#if comparing}
        <section class="rounded-box-sm bg-well p-3 text-sm wrap-anywhere" role="status" use:reveal>
            <h3 class="font-semibold">Latest saved review · {states[response.status].label}</h3>
            <p class="mt-2 label">Message to the applicant</p>
            <p class="whitespace-pre-wrap">{response.message || 'No message'}</p>
            <p class="mt-2 label">Private reviewer note</p>
            <p class="whitespace-pre-wrap">{response.note || 'No note'}</p>
            {#if response.canReview}
                {#if resubmitted}<p class="mt-2">The applicant submitted again. Check the new answers above before deciding.</p>{/if}
                <p class="mt-2">Your edits are below. Fields you left unchanged use the latest saved text. Nothing has been sent.</p>
            {:else}
                <p class="mt-2">The decision is final. You can read your unsaved edits until you close this window.</p>
            {/if}
        </section>
    {/if}
    {#if response.canReview}
        <div class="mt-1 flex flex-col gap-3 border-t border-line pt-3">
            <Select label="Review status" bind:value={status} options={actions} disabled={busy} />
            <Field label="Message to the applicant" hint="Visible to the applicant when you save.">
                <textarea rows="3" maxlength="1000" disabled={busy} bind:value={message} class="w-full px-3 py-2 text-sm"></textarea>
            </Field>
            <Field label="Private reviewer note" hint="Only authorised reviewers can read this note.">
                <textarea rows="3" maxlength="1000" disabled={busy} bind:value={note} class="w-full px-3 py-2 text-sm"></textarea>
            </Field>
        </div>
    {:else if comparing}
        {#if message !== (response.message ?? '')}
            <p class="label">Your unsent message</p>
            <p class="whitespace-pre-wrap text-sm wrap-anywhere">{message || 'Cleared'}</p>
        {/if}
        {#if note !== (response.note ?? '')}
            <p class="label">Your unsaved private note</p>
            <p class="whitespace-pre-wrap text-sm wrap-anywhere">{note || 'Cleared'}</p>
        {/if}
    {:else if response.note}
        <div class="border-t border-line pt-3">
            <p class="label">Private reviewer note</p>
            <p class="mt-1 whitespace-pre-wrap text-sm wrap-anywhere">{response.note}</p>
        </div>
    {/if}
    {#snippet footer()}
        <div class="flex w-full flex-wrap items-center justify-end gap-2">
            {#if error}<p class="mr-auto min-w-48 flex-1 text-sm text-danger" role="alert">{error}</p>{/if}
            <Button variant="subtle" disabled={busy} onclick={close}>Close</Button>
            {#if stale}
                <Button variant="accent" disabled={busy} onclick={reload}>{busy ? 'Reloading…' : 'Reload and compare'}</Button>
            {:else if comparing && response.canReview}
                <Button variant="subtle" onclick={useSaved}>Use saved review</Button>
                <Button variant="accent" onclick={() => comparing = false}>Keep my edits</Button>
            {:else if !department && pending(response.status)}
                <Button disabled={busy} onclick={() => save(true)}>{busy ? 'Withdrawing…' : 'Withdraw'}</Button>
            {:else if response.canReview}
                <Button variant="accent" disabled={busy} onclick={() => save(false)}>{busy ? 'Saving…' : 'Save review'}</Button>
            {/if}
        </div>
    {/snippet}
</Modal>
