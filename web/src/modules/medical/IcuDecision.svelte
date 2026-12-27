<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import { explain } from './common.js'

    let { file, onclose, saved } = $props()
    // Keep the exact transition the clinician reviewed, even if a push refreshes the open file.
    const { id, name, version, stepdown } = untrack(() => ({
        id: file.id, name: file.name, version: file.icu.version, stepdown: file.icu.active,
    }))
    const title = stepdown ? 'Step down from ICU' : 'Admit to ICU'
    let reason = $state(''), error = $state(''), busy = $state(false), outdated = $state(false)
    const stale = $derived(outdated || id !== file.id || version !== file.icu?.version ||
        !(stepdown ? file.can.icuStepdown : file.can.icuAdmit))
    const ready = $derived(!stale && !busy && [...reason.trim()].length >= 3)
    async function save() {
        if (!ready) return
        busy = true
        error = ''
        try {
            await call(stepdown ? 'medical.icu.stepdown' : 'medical.icu.admit', { id, version, reason: reason.trim() })
            toast(stepdown ? 'ICU step-down recorded.' : 'ICU admission recorded.', 'success')
            saved()
        } catch (err) {
            if (['icu_changed', 'stale', 'restricted', 'no_permission', 'session_changed'].includes(err.code)) outdated = true
            else error = explain(err)
        } finally { busy = false }
    }
</script>

<Modal {title} onclose={() => !busy && onclose()} draftKey={false}>
    <p class="text-[15px] font-semibold break-words">{name} <span class="ml-2 text-sm font-normal text-muted">{id}</span></p>
    {#if stale && !busy}
        <p role="alert" class="text-sm text-danger">The ICU status or your access changed. Review the latest file before continuing.</p>
    {:else}
        <p class="text-sm text-muted">
            {stepdown ? 'This ends the ICU stay. Hospital discharge and bed assignments stay unchanged.' :
                'This adds the patient to the private ICU list. Bed assignments stay the same.'}
        </p>
        <div data-no-draft>
            <TextArea label={stepdown ? 'Reason for step-down' : 'Reason for admission'} bind:value={reason}
                maxlength={320} disabled={busy} hint="3 to 320 characters. Saved in the private ICU history." />
        </div>
        {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {/if}
    {#snippet footer()}
        {#if stale && !busy}
            <Button onclick={saved}>Review file</Button>
        {:else}
            <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
            <Button disabled={!ready} onclick={save}>{busy ? 'Saving…' : title}</Button>
        {/if}
    {/snippet}
</Modal>
