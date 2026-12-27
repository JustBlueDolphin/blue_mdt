<script>
    // Discovery on a court document: a lawyer asks for records, the court approves or denies.
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { session } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import RefChip from '$lib/components/RefChip.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import { fail } from './util.js'

    let { doc, asking = $bindable(), busy = $bindable(), onchange } = $props()

    const me = $derived(session.me?.citizenid)

    async function request() {
        if (busy) return
        busy = true
        try {
            await call('courts.requestDiscovery', { docId: doc.id, request: asking.request, items: doc.links.filter((l) => asking.items.includes(`${l.type}:${l.id}`)) })
            asking = null
            toast('Discovery requested', 'success')
            await onchange()
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }

    async function decide(row, approve) {
        if (!(await confirm({ title: approve ? 'Approve discovery?' : 'Deny discovery?', body: approve ? `${row.requestedName} becomes a named reader of each record you may share.` : 'The requester is told it was denied.', confirm: approve ? 'Approve' : 'Deny', danger: !approve }))) return
        if (busy) return
        busy = true
        try {
            const result = await call('courts.decideDiscovery', { id: row.id, approve })
            const failed = (result.results ?? []).filter((r) => r.result !== 'shared').length
            toast(failed ? `${failed} record(s) could not be shared by you.` : `Discovery ${result.status}`, failed ? 'info' : 'success')
            await onchange()
        } catch (err) {
            fail(err)
        } finally { busy = false }
    }

    const DISCOVERY_TONE = { pending: 'amber', approved: 'green', denied: 'red' }
</script>

<Card title="Discovery" count={doc.discovery.length} open={doc.can.request || doc.discovery.length > 0}>
    {#snippet actions()}
        {#if doc.can.request && !asking}<Button size="sm" variant="subtle" onclick={() => (asking = { request: '', items: [] })}>Request</Button>{/if}
    {/snippet}
    {#if asking}
        <div class="flex flex-col gap-2 part">
            <TextArea label="What you need and why" bind:value={asking.request} maxlength={1000} rows={3} />
            {#if doc.links.length}
                <span class="label">Records</span>
                {#each doc.links as l (l.type + l.id)}
                    <label class="flex items-center gap-2 text-sm">
                        <input type="checkbox" value={`${l.type}:${l.id}`} bind:group={asking.items} />
                        <RefChip type={l.type} id={l.id} />
                    </label>
                {/each}
            {/if}
            <div class="flex justify-end gap-2">
                <Button size="sm" variant="subtle" onclick={() => (asking = null)}>Cancel</Button>
                <Button size="sm" disabled={busy || !asking.request.trim()} onclick={request}>Send</Button>
            </div>
        </div>
    {/if}
    {#each doc.discovery as d (d.id)}
        <div class="flex flex-col gap-1 part">
            <div class="flex items-center justify-between gap-2">
                <span class="text-sm font-semibold">{d.requestedName}</span>
                <Badge status={{ label: d.status, tone: DISCOVERY_TONE[d.status] ?? 'grey' }} />
            </div>
            <p class="text-sm text-muted">{d.request}</p>
            {#if d.items.length}<div class="flex flex-wrap gap-1">{#each d.items as l (l.type + l.id)}<RefChip type={l.type} id={l.id} />{/each}</div>{/if}
            <p class="sub"><span>{ago(d.createdAt)}</span>{#if d.decidedBy}<span>{d.status} by {d.decidedBy}</span>{/if}{#if d.note}<span>{d.note}</span>{/if}</p>
            {#if d.result?.some((r) => r.result !== 'shared')}<p class="text-xs" style="color: var(--tone-amber)">{d.result.filter((r) => r.result !== 'shared').length} record(s) were not shared.</p>{/if}
            {#if d.status === 'pending' && doc.can.decide && d.requestedBy !== me}
                <div class="flex gap-1 pt-1">
                    <Button size="sm" disabled={busy} onclick={() => decide(d, true)}>Approve</Button>
                    <Button size="sm" variant="danger" disabled={busy} onclick={() => decide(d, false)}>Deny</Button>
                </div>
            {/if}
        </div>
    {:else}
        {#if !asking}<p class="text-sm text-dim">No discovery requests.</p>{/if}
    {/each}
</Card>
