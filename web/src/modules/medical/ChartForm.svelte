<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call } from '$lib/api.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import Select from '$lib/components/Select.svelte'
    import { explain, limit, options, purposes } from './common.js'

    let { file, paper = false, onclose, saved } = $props()
    const groups = ['', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'].map(value => ({ value, label: value || 'Unknown' }))
    let form = $state(untrack(() => paper ? { kind: 'work', result: 'fit', notes: '' } : {
        height: '', weight: '', allergies: '', conditions: '', medicine: '', contact: '',
        ...file.profile, version: file.version, warning: file.warning, released: file.released,
    }))
    const range = (value, max) => ((value ?? '') === '' ? null : limit(value, 1, max))
    const refused = $derived(!paper && (range(form.height, 300) || range(form.weight, 600)))
    let error = $state(''), busy = $state(false)

    async function save() {
        if (busy) return
        error = ''
        busy = true
        try {
            const payload = { ...$state.snapshot(form), id: file.id }
            if (paper) await call('medical.paper', payload)
            else await call('medical.save', payload)
            toast(paper ? 'Certificate signed.' : 'Patient details updated.', 'success')
            saved()
        } catch (err) {
            error = explain(err)
        } finally { busy = false }
    }
</script>

<Modal title={(paper ? 'Certificate' : 'Patient details') + ', ' + file.name} width={650} onclose={() => !busy && onclose()}>
    {#if paper}
        <Select label="Certificate" options={options(purposes)} bind:value={form.kind} />
        {#if form.kind !== 'death'}<Select label="Assessment" options={options({ fit: 'Fit', unfit: 'Not fit' })} bind:value={form.result} />{/if}
        <TextArea label={form.kind === 'death' ? 'Circumstances of death' : 'Notes'} bind:value={form.notes} maxlength={500} />
        <p class="text-sm text-muted">Signing adds a dated certificate to the file. Licences and character status stay the same.</p>
    {:else}
        <div class="grid grid-cols-3 gap-3">
            <Select label="Blood type" options={groups} bind:value={form.blood} />
            <TextField label="Height (cm)" type="number" bind:value={form.height} error={range(form.height, 300)} />
            <TextField label="Weight (kg)" type="number" bind:value={form.weight} error={range(form.weight, 600)} />
        </div>
        <TextField label="Allergies" maxlength={320} bind:value={form.allergies} />
        <TextField label="Conditions" maxlength={320} bind:value={form.conditions} />
        <TextField label="Regular medicine" maxlength={320} bind:value={form.medicine} />
        <TextField label="Emergency contact" maxlength={160} bind:value={form.contact} />
        <TextField label="Warning" maxlength={180} bind:value={form.warning} disabled={form.released && !file.can.release} />
        {#if file.can.release || form.released}
            <label class="flex items-center gap-3 text-sm">
                <Toggle checked={form.released} onchange={(value) => form.released = value} />
                Share only the warning with police and DOJ
            </label>
        {:else}
            <p class="text-sm text-muted">Only medical staff can see this warning.</p>
        {/if}
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
        <Button disabled={busy || !!refused || (paper ? form.kind === 'death' && !form.notes.trim() : form.released && !form.warning.trim())} onclick={save}>
            {paper ? 'Sign certificate' : 'Save details'}
        </Button>
    {/snippet}
</Modal>
