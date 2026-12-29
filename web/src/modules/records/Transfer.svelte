<script>
    // One custody step: transfer to an officer or locker, release to a person, or destroy. Always with a reason.
    import { Button, Segmented } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import { recordError } from './common.js'

    let { item, onclose, ondone, onrefresh } = $props()

    let action = $state('transfer')
    let target = $state('locker')
    let locker = $state(null)
    let officer = $state(null)
    let person = $state(null)
    let reason = $state('')
    let lockers = $state([])
    let saving = $state(false)
    let error = $state(null)
    let changed = $state(false)
    let needsRefresh = $state(false)

    $effect(() => {
        call('records.lockers.list', {}).then((result) => (lockers = result.rows ?? [])).catch(() => (lockers = []))
    })

    const ready = $derived(item.can.transfer && item.custodyStep && reason.trim().length >= 3 && (action === 'destroy' || (action === 'release' ? person : target === 'locker' ? locker : officer)))
    const confirmLabel = $derived(action === 'destroy' ? 'Confirm destruction' : 'Confirm ' + action)

    async function refresh() {
        saving = true
        needsRefresh = true
        error = null
        try {
            await onrefresh()
            changed = true
            needsRefresh = false
        } catch (err) {
            error = recordError(err) ?? errorText(err)
        } finally {
            saving = false
        }
    }

    async function submit() {
        if (saving || needsRefresh || !ready) return
        saving = true
        error = null
        const to = action === 'release' ? { id: person?.id } : action === 'transfer' ? (target === 'locker' ? { type: 'locker', id: locker } : { type: 'officer', id: officer?.id }) : undefined
        try {
            await call('records.evidence.transfer', { id: item.id, expectedStep: item.custodyStep, action, reason, ...(to ? { to } : {}) })
            toast('Custody updated', 'success')
            ondone?.()
            onclose()
        } catch (err) {
            if (err?.code === 'stale' || err?.code === 'evidence_closed') await refresh()
            else error = recordError(err) ?? errorText(err)
        } finally {
            saving = false
        }
    }
</script>

<Modal title="Change custody" width={560} onclose={() => saving || onclose()}>
    {#if needsRefresh}
        <p role="alert" class="text-sm text-danger">Custody changed. Refresh to see the current holder before recording this action.</p>
    {:else if item.status !== 'held'}
        <p role="alert" class="text-sm text-danger">{item.status === 'released' ? 'Released to ' + item.holderName : 'Destroyed'}. No further custody changes are possible.</p>
    {:else}
        <p class="text-sm text-muted">Held by <span class="text-text">{item.holderName ?? item.holderId}</span> (custody entry #{item.custodyStep}). Every step is logged with you, the time and the reason, and can't be changed later.</p>
        {#if !item.can.transfer}
            <p role="alert" class="text-sm text-danger">You can no longer change custody.</p>
        {:else if changed}
            <p role="alert" class="text-sm text-danger">Custody changed. Review the new holder and your action before confirming.</p>
        {/if}
    {/if}
    <div class="contents" inert={saving}>
        <Segmented bind:value={action} options={[{ value: 'transfer', label: 'Transfer' }, { value: 'release', label: 'Release' }, { value: 'destroy', label: 'Destroy' }]} />
        {#if action === 'transfer'}
            <Segmented bind:value={target} options={[{ value: 'locker', label: 'To a locker' }, { value: 'officer', label: 'To an officer' }]} />
            {#if target === 'locker'}
                <Select label="Locker" bind:value={locker} placeholder="Choose a locker" options={lockers.map((l) => ({ value: l.id, label: l.location ? `${l.name} (${l.location})` : l.name }))} />
            {:else}
                <RecordPicker label="Officer" types={['officer']} bind:value={officer} />
            {/if}
        {:else if action === 'release'}
            <RecordPicker label="Released to" types={['person']} bind:value={person} />
        {:else}
            <p class="text-sm" style="color: var(--tone-red)">Destroyed evidence takes no further custody steps.</p>
        {/if}
        <TextArea label="Reason" bind:value={reason} maxlength={255} rows={3} placeholder="Booked into the evidence room, sent to the lab, returned to its owner…" />
    </div>
    {#if error}<p class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={saving} onclick={onclose}>Cancel</Button>
        {#if needsRefresh}
            <Button disabled={saving} onclick={refresh}>Refresh custody</Button>
        {:else}
            <Button variant={action === 'destroy' ? 'danger' : 'filled'} disabled={!ready || saving} onclick={submit}>{changed ? confirmLabel : 'Record'}</Button>
        {/if}
    {/snippet}
</Modal>
