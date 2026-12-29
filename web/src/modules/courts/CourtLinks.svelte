<script>
    import { onDestroy } from 'svelte'
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { can, session } from '$lib/session.svelte.js'
    import { open } from '$lib/router.svelte.js'
    import { forgetRefs } from '$lib/refs.js'
    import Card from '$lib/components/Card.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import FileDoc from './FileDoc.svelte'
    import { DOC_STATUS, fail, inheritedVisibility, kindLabel, say } from './util.js'
    import { filingNumber, readFiling } from './filing.js'

    let { type, record } = $props()
    let page = $state(1), rows = $state([]), total = $state(0), error = $state(null)
    let seed = $state.raw(null), busy = $state(false), revision = $state(0)
    const caseNo = $derived(filingNumber(type, record))
    let active = true
    onDestroy(() => { active = false })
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

    async function readSource(sourceType, id) {
        const generation = session.generation
        const source = await readFiling(call, sourceType, id)
        if (!active || generation !== session.generation || type !== sourceType || record.id !== id) throw 'session_changed'
        if (!can('court.create')) throw 'no_permission'
        return { ...source, sourceVisibility: source.visibility, visibility: inheritedVisibility(source, 'court') }
    }

    async function prepare() {
        if (busy || seed) return
        busy = true
        try {
            seed = await readSource(type, record.id)
            forgetRefs()
        } catch (err) {
            if (active) fail(err)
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
{#if seed}<FileDoc {seed} refresh={readSource} onclose={(id) => { seed = null; if (id) { page = 1; revision++ } }} />{/if}
