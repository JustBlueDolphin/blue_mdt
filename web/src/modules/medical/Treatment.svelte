<script>
    import { storage } from '$lib/storage.js'
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Select from '$lib/components/Select.svelte'
    import { explain, limit, options, outcomes } from './common.js'
    import BodyMap from './BodyMap.svelte'

    let { file, run, onclose, saved } = $props()
    let busy = $state(false), error = $state(''), lost = $state(false)
    const key = untrack(() => ['medical', session.me.citizenid, file.id, run?.id ?? 0].join('.'))
    function fresh() {
        return {
            near: file.scene.near, injuries: { ...file.scene.injuries }, bleed: file.scene.bleed,
            location: run?.location ?? file.scene.location ?? '', findings: '', treatment: '', medicine: '',
            outcome: 'treated', minutes: 0, bill: 0, call: run?.id,
        }
    }
    function restore() {
        try { return JSON.parse(storage.getItem(key)) } catch { return null }
    }
    const existing = restore()
    let form = $state(untrack(() => existing ?? fresh()))
    let restored = $state(!!existing)
    const badMinutes = $derived(limit(form.minutes ?? 0, 0, 1440)), badBill = $derived(limit(form.bill ?? 0, 0, 1000000))
    const ready = $derived(form.treatment.trim() && form.location.trim() && !badMinutes && !badBill)
    let committed = false
    const initial = untrack(() => JSON.stringify(form))
    $effect(() => {
        const draft = JSON.stringify(form)
        if (committed || (!restored && draft === initial)) return
        try { storage.setItem(key, draft) } catch { /* storage may be disabled in the game */ }
    })
    function reset() {
        try { storage.removeItem(key) } catch {}
        form = fresh()
        restored = false
        lost = false
        error = ''
    }
    function add(text) {
        if (!form.treatment.includes(text)) form.treatment = [form.treatment, text].filter(Boolean).join(', ').slice(0, 500)
    }
    async function submit() {
        if (busy || !ready) return
        busy = true
        error = ''
        try {
            await call('medical.treat', { ...$state.snapshot(form), id: file.id, minutes: form.minutes ?? 0, bill: form.bill ?? 0 })
            committed = true
            try { storage.removeItem(key) } catch {}
            toast('Treatment recorded.', 'success')
            saved()
        } catch (err) {
            error = explain(err)
            lost = err.code === 'patient_left'
        } finally { busy = false }
    }
</script>

<Modal title={'Treatment, ' + file.name} draftKey={false} width={950} onclose={() => !busy && onclose()}>
    {#if file.warning || file.profile.allergies}
        <div class="notice flex flex-wrap gap-x-5 gap-y-1 break-words" style="--tone: var(--tone-amber)">
            {#if file.warning}<p><strong class="mr-2 text-[var(--tone)]">Medical alert</strong>{file.warning}</p>{/if}
            {#if file.profile.allergies}<p><strong class="mr-2 text-[var(--tone)]">Allergies</strong>{file.profile.allergies}</p>{/if}
        </div>
    {/if}
    {#if restored}
        <div class="flex items-center justify-between gap-2 text-sm text-muted">
            <span>Draft restored. Check the patient and findings.</span>
            <Button size="sm" variant="subtle" onclick={reset}>Start over</Button>
        </div>
    {/if}
    <div class="grid grid-cols-[minmax(0,0.9fr)_minmax(0,1.1fr)] items-start gap-5">
        <section class="flex min-w-0 flex-col gap-2">
            <h3 class="text-[15px] font-semibold">{form.near ? 'Nearby patient injuries' : 'Manual findings'}</h3>
            <BodyMap bind:injuries={form.injuries} />
            <p class="text-center text-[13px] text-dim">Select a part to raise severity. After 4 it clears.</p>
        </section>
        <div class="flex min-w-0 flex-col gap-3">
            {#if form.call}
                <div class="flex items-center gap-2">
                    <div class="min-w-0 flex-1 break-words">
                        <p class="text-sm font-semibold">Call #{form.call} {run?.code} {run?.title}</p>
                        {#if run?.at}<p class="sub">{dateTime(run.at)}</p>{/if}
                    </div>
                    <Button size="sm" variant="subtle" onclick={() => (form.call = undefined)}>Unlink</Button>
                </div>
            {/if}
            <div class="flex gap-3">
                <TextField class="flex-1" label="Location" maxlength={120} bind:value={form.location} />
                <Select class="w-28" label="Bleeding" options={[0,1,2,3,4].map(value => ({ value, label: value ? value + ' / 4' : 'None' }))} bind:value={form.bleed} />
            </div>
            <TextField label="Other findings" maxlength={320} bind:value={form.findings} />
            <div class="flex flex-col gap-1.5">
                <TextField label="What was done" maxlength={500} bind:value={form.treatment} onenter={submit} />
                <div class="flex flex-wrap gap-1">
                    {#each ['Bandaged', 'Revived', 'Examined', 'Transported'] as option}
                        <Button size="sm" variant="subtle" onclick={() => add(option)}>{option}</Button>
                    {/each}
                </div>
            </div>
            <TextField label="Medicine given" maxlength={200} bind:value={form.medicine} />
            <div class="flex flex-wrap gap-3">
                <Select class="min-w-32 flex-1" label="Outcome" options={options(outcomes)} bind:value={form.outcome} />
                <TextField class="w-24" label="Minutes" type="number" bind:value={form.minutes} error={badMinutes} />
                <TextField class="w-28" label="Bill ($)" type="number" bind:value={form.bill} error={badBill} />
            </div>
            <p class="text-[13px] text-dim">{session.me.name} signs when you save. Payments are recorded separately.</p>
        </div>
    </div>
    {#snippet footer()}
        <div class="flex flex-wrap items-center justify-end gap-2">
            {#if error}<p class="mr-auto text-sm text-danger" role="alert">{error}</p>{/if}
            {#if lost}<Button variant="subtle" onclick={() => { form.near = false; lost = false; error = '' }}>Use manual entry</Button>{/if}
            <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
            <Button disabled={busy || lost || !ready} onclick={submit}>{busy ? 'Saving…' : 'Save treatment'}</Button>
        </div>
    {/snippet}
</Modal>
