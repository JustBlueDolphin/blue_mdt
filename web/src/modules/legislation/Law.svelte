<script>
    // One law: every version's text (frozen when its bill went to the vote) and the charges in force under it.
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { open, setTitle } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import DocView from '$lib/components/DocView.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import ChargeSummary from './ChargeSummary.svelte'
    import { KINDS, LAW_STATUS, fail } from './util.js'

    let { params = {}, tab } = $props()

    let law = $state(null)
    let error = $state(null)
    let picked = $state(null)
    let draft = $state(null)
    let busy = $state(false)

    async function load() {
        try {
            law = await call('legislation.law', { id: params.id })
            error = null
            setTitle(tab.key, law.title, `${law.id} - Law`)
            if (!law.versions.some((v) => v.version === picked)) picked = law.version ?? law.versions[0]?.version ?? null
        } catch (err) {
            error = errorText(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => onPush('laws.changed', (data) => data?.id === params.id && load()))

    const version = $derived(law?.versions.find((v) => v.version === picked) ?? null)
    // In force under a version: created by it or an earlier one, and not repealed by the time it took effect.
    const charges = $derived(
        version ? law.charges.filter((c) => c.version <= version.version && (!c.repealedAt || c.repealedAt > version.effectiveAt)) : [],
    )
    const now = Date.now() / 1000

    function startBill(kind) {
        draft = { kind, title: kind === 'repeal' ? `Repeal of the ${law.title}` : `Amendment to the ${law.title}` }
    }

    async function createBill() {
        if (busy || !draft?.title.trim()) return
        busy = true
        try {
            const { id } = await call('legislation.createBill', { kind: draft.kind, lawId: law.id, title: draft.title })
            draft = null
            open('bill', { id })
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
        <Button variant="subtle" class="self-start" onclick={load}>Try again</Button>
    {:else if !law}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1 basis-80">
                <h1 class="truncate" title={law.title}>{law.title}</h1>
                <div class="facts">
                    <Badge status={LAW_STATUS[law.status] ?? { label: law.status, tone: 'grey' }} />
                    {#if law.version}<span>Version {law.version}</span>{/if}
                    {#if law.pending}<span>Version {law.pending.version} ({KINDS[law.pending.kind] ?? law.pending.kind}) takes effect {dateTime(law.pending.effectiveAt)}</span>{/if}
                </div>
            </div>
            {#if session.mode === 'mdt' && law.can?.amend && law.status !== 'repealed'}
                <div class="flex flex-wrap gap-2">
                    <Button variant="danger" onclick={() => startBill('repeal')}>Draft repeal</Button>
                    <Button onclick={() => startBill('amend')}>Draft amendment</Button>
                </div>
            {/if}
        </header>

        <div class="cols">
            <div>
                <Card title="Version history" count={law.versions.length}>
                    {#each law.versions as v (v.version)}
                        <button class="row" aria-pressed={v.version === picked} disabled={v.version === picked} onclick={() => (picked = v.version)}>
                            <span class="min-w-0 flex-1">
                                <span class="flex flex-wrap items-center gap-2 text-sm font-semibold">
                                    Version {v.version}
                                    {#if v.version === law.version}<Badge status={{ label: 'Current', tone: 'green' }} />
                                    {:else if v.effectiveAt > now}<Badge status={{ label: 'Upcoming', tone: 'amber' }} />{/if}
                                </span>
                                <span class="sub"><span>{KINDS[v.kind] ?? v.kind}</span><span>Effective {dateTime(v.effectiveAt)}</span></span>
                                {#if v.enactedBy}<span class="sub">Signed by {v.enactedBy}</span>{/if}
                            </span>
                            {#if v.version === picked}<Icon name="check" size={16} />{/if}
                        </button>
                    {:else}
                        <p class="text-sm text-dim">This law has no versions.</p>
                    {/each}
                </Card>
            </div>
            {#if version}
                <div>
                    <Card title={`Text of version ${version.version}`} class="fill">
                        <div class="sub">
                            <span>{version.effectiveAt > now ? 'Takes effect' : 'In force from'} {dateTime(version.effectiveAt)}</span>
                            {#if version.billId}<RefChip type="bill" id={version.billId} />{/if}
                        </div>
                        <DocView class="overflow-y-auto" html={version.html ?? ''} empty={version.kind === 'repeal' ? 'This version repeals the law.' : 'No text.'} />
                    </Card>
                </div>
                <div>
                    <Card title={`Charges under version ${version.version}`} count={charges.length} open={charges.length > 0}>
                        {#each charges as c (c.id)}
                            <button class="row" onclick={() => open('penal-code', { charge: c.id })}>
                                <ChargeSummary charge={c} />
                            </button>
                        {:else}
                            <p class="text-sm text-dim">No charges under this version.</p>
                        {/each}
                    </Card>
                </div>
            {/if}
        </div>
    {/if}
</div>

{#if draft}
    <Modal title={draft.kind === 'repeal' ? 'Draft a repeal' : 'Draft an amendment'} onclose={() => (draft = null)}>
        <TextField label="Bill title" bind:value={draft.title} maxlength={160} onenter={createBill} />
        <p class="text-sm text-muted">
            {draft.kind === 'repeal' ? 'When the repeal takes effect, all charges under this law end.' : 'The draft starts with the charges in force now. Edit the charges and explain the changes in the bill.'}
        </p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (draft = null)}>Cancel</Button>
            <Button disabled={busy || !draft.title.trim()} onclick={createBill}>Create bill</Button>
        {/snippet}
    </Modal>
{/if}
