<script>
    // Write the body in the editor before filing. Parent and police records can prefill the draft.
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { forgetRefs } from '$lib/refs.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Parties from './Parties.svelte'
    import { refreshFiling } from './filing.js'
    import { DOC_KINDS, JUDICIAL, VISIBILITY, canCourt, fail, inheritedVisibility } from './util.js'

    let { parent = null, seed = null, refresh, onclose } = $props()

    const judge = canCourt('court.rule')
    const kinds = DOC_KINDS.filter((k) => judge || !JUDICIAL.includes(k.value))
    const hasWarrants = session.recordTypes?.some((t) => t.name === 'warrant')

    let reviewed = $state.raw(untrack(() => seed))
    let form = $state(untrack(() => ({
        kind: seed?.kind ?? 'motion', title: seed?.title ?? '', caseNo: seed?.caseNo ?? parent?.caseNo ?? '', visibility: seed?.visibility ?? inheritedVisibility(parent, 'court'),
        parties: (seed?.parties ?? parent?.parties ?? []).map((p) => ({ citizenid: p.citizenid, role: p.role, name: p.name })), warrant: null, links: seed?.links ?? [],
    })))
    let busy = $state(false)
    const changed = $derived(reviewed !== seed)
    const ready = $derived(!busy && form.title.trim() && form.links.length <= 20 && form.parties.length <= 20)

    const visibilities = $derived(Object.entries(VISIBILITY)
        .filter(([v]) => v !== 'sealed' || can('court.seal'))
        .filter(([v]) => v !== 'public')
        .map(([value, v]) => ({ value, label: v.label })))

    async function submit() {
        if (!ready) return
        busy = true
        try {
            if (reviewed) {
                const fresh = await refresh(reviewed.type, reviewed.id)
                if (refreshFiling(form, reviewed, fresh)) {
                    forgetRefs()
                    reviewed = fresh
                    return
                }
            }
            const { id, aclSkipped } = await call('courts.fileDoc', {
                kind: form.kind, title: form.title, caseNo: form.caseNo, visibility: form.visibility, status: 'draft', parentId: parent?.id,
                parties: form.parties.map((p) => ({ citizenid: p.citizenid, role: p.role })),
                warrantId: form.kind === 'warrant' ? form.warrant?.id : undefined,
                links: form.links.map((l) => ({ type: l.type, id: l.id })),
            })
            if (aclSkipped) toast('Draft saved. You may not add named readers, so the parties only see it through their department.', 'info')
            onclose(id)
            open('court-doc', { id })
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }
</script>

<Modal title={parent ? `File in ${parent.caseNo ?? parent.id}` : 'New court document'} width={640} onclose={() => busy || onclose()}>
    <p class="text-sm text-muted">Write the document in the draft, then file it to notify the parties.{can('court.publish') ? ' Publish it through Access after filing.' : ''}</p>
    {#if changed}
        <p class="text-sm text-muted">The {reviewed.type} now suggests “{reviewed.title}” with {VISIBILITY[reviewed.visibility].label.toLowerCase()} visibility. Your edits are still here.</p>
    {/if}
    {#if reviewed?.limited}<p class="text-sm text-danger">Only the first 20 parties and 20 links were included. Check them before saving.</p>{/if}
    <div class="contents" inert={busy}>
        <div class="grid grid-cols-2 gap-3">
            <Select label="Type" bind:value={form.kind} options={kinds} />
            <TextField label="Case number" bind:value={form.caseNo} maxlength={32} placeholder="CR-2026-0142" />
        </div>
        <TextField label="Title" bind:value={form.title} maxlength={160} placeholder="Motion to suppress evidence" />
        <Select label="Visibility" bind:value={form.visibility} options={visibilities} />
        {#if (reviewed?.sourceVisibility ?? parent?.visibility) === 'sealed' && form.visibility !== 'sealed'}
            <p class="text-sm text-danger">The source is sealed. Check the title, parties and visibility before saving.</p>
        {/if}
        {#if form.kind === 'warrant' && hasWarrants}
            <RecordPicker types={['warrant']} label="Warrant record" bind:value={form.warrant} />
        {/if}
        <RecordPicker multiple label="Linked records" bind:value={form.links} placeholder="Reports, cases, evidence, laws…" />
        {#if form.links.length > 20}<p class="text-sm text-danger">Keep up to 20 links.</p>{/if}
        <div class="flex flex-col gap-2">
            <span class="label">Parties</span>
            {#key reviewed}<Parties bind:parties={form.parties} editing />{/key}
            {#if form.parties.length > 20}<p class="text-sm text-danger">Keep up to 20 parties.</p>{/if}
            <p class="text-xs text-dim">{can('court.access') ? 'Naming a prosecutor, defense attorney, judge or officer grants them read access. Other roles receive no automatic access.' : 'Ask an access manager to grant readers outside your department access to this filing.'}</p>
        </div>
    </div>
    {#snippet footer()}
        {#if changed}<p role="alert" class="flex-1 text-sm text-danger">The {reviewed.type} changed. Review the title, parties, links and visibility.</p>{/if}
        <Button variant="subtle" disabled={busy} onclick={() => onclose()}>Cancel</Button>
        <Button disabled={!ready} onclick={submit}>{changed ? 'Confirm draft' : 'Create draft'}</Button>
    {/snippet}
</Modal>
