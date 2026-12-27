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

    let { initial = null, onclose, oncreated } = $props()
    const types = [{ value: 'vehicle', label: 'Vehicle' }, { value: 'person', label: 'Person' }]
        .filter((t) => can(t.value === 'vehicle' ? 'vehicle.view' : 'people.view'))
    let subject = $state(untrack(() => initial))
    let subjectType = $state(untrack(() => initial?.type ?? types[0]?.value))
    let title = $state(''), busy = $state(false), error = $state(null)

    async function create() {
        if (busy || !title.trim() || !subject || subject.type !== subjectType) return
        const generation = session.generation
        busy = true
        error = null
        try {
            const { id } = await call('vehicles.bolo.save', { title, subjectType, subject: subject.id })
            if (generation !== session.generation) return
            oncreated?.()
            onclose()
            if (!open('bolo', { id })) toast('BOLO saved. Find it in BOLOs.')
        } catch (err) { error = errorText(err) }
        finally { busy = false }
    }
</script>

<Modal title="New BOLO" onclose={() => busy || onclose()}>
    <TextField label="BOLO title" bind:value={title} disabled={busy} maxlength={160} placeholder="What should officers look for?" onenter={create} />
    <div data-no-draft>
        <Select label="Subject type" options={types} bind:value={subjectType} onchange={() => (subject = null)} disabled={busy} />
    </div>
    {#key subjectType}
        <RecordPicker label="Subject" types={[subjectType]} bind:value={subject} disabled={busy} placeholder={subjectType === 'vehicle' ? 'Plate or VIN' : 'Name or citizen number'} />
    {/key}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
        <Button disabled={busy || !title.trim() || !subject} onclick={create}>Create BOLO</Button>
    {/snippet}
</Modal>
