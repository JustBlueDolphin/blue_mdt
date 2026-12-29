<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Field from '$lib/components/Field.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Select from '$lib/components/Select.svelte'
    import { chartContext, explain, limit, options, purposes } from './common.js'

    let { file, paper = false, onclose, saved } = $props()
    // Freeze the reviewed chart so a refresh cannot rebase an edit.
    const { id, version, author, draftKey } = untrack(() => chartContext(file, paper, session.me.citizenid))
    const groups = ['', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'].map(value => ({ value, label: value || 'Unknown' }))
    let form = $state(untrack(() => paper ? { kind: 'work', result: 'fit', notes: '' } : {
        height: '', weight: '', allergies: '', conditions: '', medicine: '', contact: '',
        ...file.profile, warning: file.warning, released: file.released,
    }))
    const range = (value, max) => ((value ?? '') === '' ? null : limit(value, 1, max))
    const refused = $derived(!paper && (range(form.height, 300) || range(form.weight, 600)))
    let error = $state(''), busy = $state(false), outdated = $state(false)
    const stale = $derived(outdated || file.id !== id || file.version !== version || author !== session.me?.citizenid)
    const ready = $derived(!busy && !stale && !refused && (paper
        ? form.kind !== 'death' || !!form.notes.trim()
        : !form.released || !!form.warning.trim()))

    // A clinician may leave an existing release alone or take it down. A changed warning
    // cannot inherit permission from an earlier edit or a restored switch.
    $effect.pre(() => {
        if (!paper && form.released && !file.can.release && (!file.released || form.warning !== file.warning)) {
            form.released = false
        }
    })

    async function save() {
        if (!ready) return
        error = ''
        busy = true
        try {
            const payload = { ...$state.snapshot(form), id, version }
            if (paper) await call('medical.paper', payload)
            else await call('medical.save', payload)
            toast(paper ? 'Certificate signed.' : 'Patient details updated.', 'success')
            saved()
        } catch (err) {
            if (err.code === 'file_changed') outdated = true
            else error = explain(err)
        } finally { busy = false }
    }
</script>

<Modal title={(paper ? 'Certificate' : 'Patient details') + ', ' + file.name + ' · ' + id} {draftKey} width={650} onclose={() => !busy && onclose()}>
    {#if stale}
        <p role="alert" class="text-sm text-danger">The patient file or your session changed. Review the latest file before continuing.</p>
    {:else if paper}
        <Select label="Certificate" options={options(purposes)} bind:value={form.kind} />
        {#if form.kind !== 'death'}<Select label="Assessment" options={options({ fit: 'Fit', unfit: 'Not fit' })} bind:value={form.result} />{/if}
        <Field label={form.kind === 'death' ? 'Circumstances of death' : 'Notes'}>
            <textarea class="resize-y px-3 py-2 text-sm leading-6" name="notes" rows={4} bind:value={form.notes} maxlength={500}></textarea>
        </Field>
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
        <Field label="Warning">
            <input class="h-9 min-w-0 px-3 text-sm" name="warning" maxlength={180} bind:value={form.warning}
                readonly={form.released && !file.can.release} />
        </Field>
        <label class="flex items-center gap-3 text-sm" class:hidden={!file.can.release && !form.released}>
            <input type="checkbox" role="switch" name="released" data-draft data-draft-with="warning"
                bind:checked={form.released} disabled={busy || (!file.can.release && !form.released)} />
            Share only the warning with police and DOJ
        </label>
        {#if !file.can.release && !form.released}
            <p class="text-sm text-muted">Only medical staff can see this warning.</p>
        {/if}
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
        {#if stale}
            <Button disabled={busy} onclick={saved}>Review file</Button>
        {:else}
            <Button disabled={!ready} onclick={save}>{paper ? 'Sign certificate' : 'Save details'}</Button>
        {/if}
    {/snippet}
</Modal>

<style>
    [role='switch'] {
        appearance: none;
        flex: none;
        width: 40px;
        height: 22px;
        padding: 3px;
        border-radius: 999px;
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }
    [role='switch']::before {
        content: '';
        display: block;
        width: 16px;
        height: 16px;
        border-radius: 50%;
        background: var(--text-muted);
    }
    [role='switch']:checked { background: var(--accent); box-shadow: none; }
    [role='switch']:checked::before { transform: translateX(18px); background: var(--action-ink); }
    @media (prefers-reduced-motion: no-preference) {
        [role='switch'], [role='switch']::before { transition: background-color 140ms, transform 140ms; }
    }
</style>
