<script>
    // Schedules a hearing, optionally for a court document (its case and parties come along).
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { limit } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Parties from './Parties.svelte'
    import { HEARING_KINDS, VISIBILITY, canCourt, fail, fromLocalInput, hearingTimeError, inheritedVisibility, toLocalInput } from './util.js'

    let { doc = null, startsAt = null, onclose } = $props()

    // Seed once, so a refresh of the underlying filing never resets a hearing in progress.
    const start = untrack(() => startsAt) ?? Math.ceil(Date.now() / 1000 / 3600 + 24) * 3600
    const judge = untrack(() => canCourt('court.rule') ? session.me : doc?.parties.find((p) => p.role === 'judge'))
    let form = $state(untrack(() => ({
        kind: 'arraignment', title: doc ? doc.title : '', caseNo: doc?.caseNo ?? '', when: toLocalInput(start), duration: 60, courtroom: '',
        visibility: doc && doc.visibility !== 'public' ? inheritedVisibility(doc, 'hearings') : 'public',
        judge: judge ? { type: 'person', id: judge.citizenid, title: judge.name } : null,
        parties: (doc?.parties ?? []).filter((p) => p.role !== 'judge').map((p) => ({ citizenid: p.citizenid, role: p.role, name: p.name })),
    })))
    let busy = $state(false)
    const timeError = $derived(hearingTimeError(form.when))
    const durationError = $derived(limit(Number(form.duration), 5, 720))
    const invalid = $derived(!form.title.trim() || !!timeError || !!durationError || form.parties.length + Number(!!form.judge) > 20)

    const visibilities = Object.entries(VISIBILITY)
        .filter(([v]) => v !== 'sealed' || can('hearings.seal'))
        .filter(([v]) => v !== 'public' || can('hearings.publish'))
        .map(([value, v]) => ({ value, label: v.label }))
    if (!visibilities.some((v) => v.value === form.visibility)) form.visibility = 'internal'

    async function submit() {
        if (busy || invalid) return
        busy = true
        try {
            const { id, aclSkipped } = await call('courts.scheduleHearing', {
                kind: form.kind, title: form.title, caseNo: form.caseNo, docId: doc?.id, startsAt: fromLocalInput(form.when), duration: Number(form.duration),
                courtroom: form.courtroom, visibility: form.visibility, judge: form.judge?.id,
                parties: form.parties.map((p) => ({ citizenid: p.citizenid, role: p.role })),
            })
            if (aclSkipped) toast('Scheduled. You may not add named readers, so parties only see it through their department.', 'info')
            onclose()
            open('hearing', { id })
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }
</script>

<Modal title="Schedule a hearing" width={640} onclose={() => busy || onclose()}>
    <div class="grid grid-cols-2 gap-3">
        <Select label="Type" bind:value={form.kind} options={HEARING_KINDS} />
        <TextField label="Case number" bind:value={form.caseNo} maxlength={32} />
    </div>
    <TextField label="Title" bind:value={form.title} maxlength={160} placeholder="State v. Reyes" />
    <div class="grid grid-cols-[minmax(234px,1fr)_110px_minmax(0,1fr)] gap-3">
        <TextField label="Starts" type="datetime-local" bind:value={form.when} error={timeError} />
        <TextField label="Minutes" type="number" bind:value={form.duration} error={durationError} />
        <TextField label="Courtroom" bind:value={form.courtroom} maxlength={48} placeholder="Courtroom 1" />
    </div>
    <div class="grid grid-cols-2 gap-3">
        <RecordPicker types={['person']} label="Judge" bind:value={form.judge} />
        <Select label="Docket" bind:value={form.visibility} options={visibilities} />
    </div>
    {#if doc?.visibility === 'sealed' && form.visibility !== 'sealed'}
        <p class="text-sm text-danger">The filing is sealed. Check the title, parties and docket visibility before scheduling.</p>
    {/if}
    <div class="flex flex-col gap-1">
        <span class="label">Parties</span>
        <Parties bind:parties={form.parties} editing hearing max={form.judge ? 19 : 20} />
        {#if form.judge && form.parties.length > 19}<p class="text-sm text-danger">Keep up to 19 parties plus the judge.</p>{/if}
        <p class="text-[13px] text-muted">Every party is notified now and reminded 30 minutes before it starts. Public hearings show on the public docket.</p>
    </div>
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
        <Button disabled={busy || invalid} onclick={submit}>Schedule</Button>
    {/snippet}
</Modal>
