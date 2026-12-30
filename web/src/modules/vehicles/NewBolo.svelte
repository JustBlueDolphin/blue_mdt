<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { lookupMessage } from './lookup.js'

    let { initial = null, stock = false, onclose, oncreated } = $props()
    const types = $derived([{ value: 'vehicle', label: 'Vehicle' }, { value: 'person', label: 'Person' }]
        .filter((t) => t.value === 'vehicle' ? can('vehicle.view') && (!stock || can('vehicle.create')) : can('people.view')))
    let subject = $state(untrack(() => initial))
    let subjectType = $state(untrack(() => initial?.type ?? types[0]?.value))
    let title = $state(''), busy = $state(false), error = $state(null)
    let plate = $state('')

    async function lookup() {
        if (busy || !plate.trim()) return
        const generation = session.generation
        busy = true
        error = null
        try {
            const car = await call('vehicles.lookup', { query: plate.trim(), stockOnly: true })
            if (generation !== session.generation) return
            subject = { type: 'vehicle', id: car.id, plate: car.plate, model: car.model }
        } catch (err) { error = lookupMessage(err.code) ?? errorText(err) }
        finally { busy = false }
    }

    async function create() {
        if (busy || !title.trim() || !subject || subject.type !== subjectType) return
        const generation = session.generation
        busy = true
        error = null
        try {
            const { id } = await call('vehicles.bolo.save', { title, subjectType, subject: subject.id, plate: subject.plate })
            if (generation !== session.generation) return
            oncreated?.()
            onclose()
            if (!open('bolo', { id })) toast('BOLO saved. Find it in BOLOs.')
        } catch (err) { error = subject.plate ? lookupMessage(err.code) ?? errorText(err) : errorText(err) }
        finally { busy = false }
    }
</script>

<Modal title="New BOLO" onclose={() => busy || onclose()}>
    <TextField label="BOLO title" bind:value={title} disabled={busy} maxlength={160} placeholder="What should officers look for?" onenter={create} />
    <div data-no-draft>
        <Select label="Subject type" options={types} bind:value={subjectType} onchange={() => { subject = null; error = null }} disabled={busy} />
    </div>
    {#if stock && subjectType === 'vehicle'}
        <div class="flex items-end gap-2" data-no-draft>
            {#if subject}
                <span class="flex-1 text-sm">{subject.plate} · {subject.model}</span>
                <Button variant="subtle" disabled={busy} onclick={() => { plate = subject.plate; subject = null; error = null }}>Change vehicle</Button>
            {:else}
                <TextField class="flex-1" label="Registered plate" maxlength={8} bind:value={plate} disabled={busy} onenter={lookup} />
                <Button variant="subtle" disabled={busy || !plate.trim()} onclick={lookup}>Look up vehicle</Button>
            {/if}
        </div>
    {:else}
        {#key subjectType}
            <RecordPicker label="Subject" types={[subjectType]} bind:value={subject} disabled={busy} placeholder={subjectType === 'vehicle' ? 'Plate or VIN' : 'Name or citizen number'} />
        {/key}
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
        <Button disabled={busy || !title.trim() || !subject} onclick={create}>Create BOLO</Button>
    {/snippet}
</Modal>
