<script>
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { open } from '$lib/router.svelte.js'
    import { resolveRef } from '$lib/refs.js'
    import Card from '$lib/components/Card.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import FileDoc from './FileDoc.svelte'
    import { DOC_STATUS, kindLabel, say } from './util.js'

    let { type, record } = $props()
    let page = $state(1), rows = $state([]), total = $state(0), error = $state(null)
    let seed = $state(null), busy = $state(false), revision = $state(0)
    const year = $derived(new Date(record.created * 1000).getUTCFullYear().toString().slice(-2))
    const caseNo = $derived('CR-' + year + '-' + (type === 'case' ? 'C' : 'R') + record.number)
    $effect(() => onPush('courts.changed', () => revision++))
    $effect(() => {
        revision
        let current = true
        error = null
        call('courts.docs', { caseNo, linkedRecord: { type, id: record.id }, page, perPage: 5 }).then((result) => {
            if (!current) return
            if (page > 1 && (page - 1) * 5 >= result.total) {
                page = Math.max(1, Math.ceil(result.total / 5))
                return
            }
            rows = result.rows
            total = result.total
        }).catch((err) => { if (current) error = say(err) })
        return () => { current = false }
    })

    async function prepare() {
        busy = true
        try {
            const list = [...(record.people ?? []), ...(record.officers ?? []).map((o) => ({ ...o, role: 'officer' }))]
            const parties = list.filter((p) => ['suspect', 'officer', 'witness'].includes(p.role))
                .map(({ citizenid, role }) => ({ citizenid, role: role === 'suspect' ? 'defendant' : role }))
                .filter((p, i, all) => all.findIndex((q) => q.role === p.role && q.citizenid === p.citizenid) === i)
            const links = [{ type, id: record.id }, ...(record.reports ?? []).map((r) => ({ type: 'report', id: r.id })),
                ...(record.evidence ?? []).map((e) => ({ type: 'evidence', id: e.id }))]
            const defendant = parties.find((p) => p.role === 'defendant')
            const name = defendant && (await resolveRef('person', defendant.citizenid))?.title
            const title = name ? 'State v. ' + name.trim().split(/\s+/).at(-1) : record.title
            seed = { caseNo, title, kind: defendant ? 'charge' : 'complaint', visibility: record.visibility, parties: parties.slice(0, 20), links: links.slice(0, 20),
                limited: parties.length > 20 || links.length > 20 }
        } finally { busy = false }
    }
</script>

<Card title="Court" count={total}>
    {#snippet actions()}
        {#if can('court.create')}<Button size="sm" variant="subtle" disabled={busy} onclick={prepare}>File with the court</Button>{/if}
    {/snippet}
    <span class="text-[13px] text-muted">Default case number {caseNo}</span>
    {#if error}<p class="text-sm text-danger">{error}</p>
    {:else}
        {#each rows as row (row.id)}
            <button class="row" onclick={() => open('court-doc', { id: row.id })}>
                <span class="min-w-0 flex-1">
                    <span class="text-sm font-semibold">{row.title}</span>
                    <span class="sub"><span>{kindLabel(row.kind)}</span><span>{row.caseNo ?? row.id}</span></span>
                </span>
                <Badge status={DOC_STATUS[row.status]} />
            </button>
        {:else}<p class="text-sm text-dim">No filings linked to this {type}.</p>{/each}
        {#if total > 5}
            <div class="flex gap-2">
                <Button size="sm" variant="subtle" disabled={page === 1} onclick={() => page--}>Previous</Button>
                <Button size="sm" variant="subtle" disabled={page * 5 >= total} onclick={() => page++}>Next</Button>
            </div>
        {/if}
    {/if}
</Card>
{#if seed}<FileDoc {seed} onclose={(id) => { seed = null; if (id) { page = 1; revision++ } }} />{/if}
