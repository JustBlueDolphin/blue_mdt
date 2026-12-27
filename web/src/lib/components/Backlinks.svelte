<script>
    // "Mentioned in": documents that reference this record, filtered to what the viewer may open.
    import { call } from '../api.js'
    import Card from './Card.svelte'
    import RefChip from './RefChip.svelte'

    let { type, id, title = 'Mentioned in' } = $props()

    let links = $state(null)

    $effect(() => {
        let live = true
        call('refs.backlinks', { type, id: String(id) })
            .then((result) => live && (links = result ?? []))
            .catch(() => live && (links = []))
        return () => (live = false)
    })
</script>

<Card {title} count={links?.length ?? null} open={links === null || links.length > 0}>
    {#if links === null}
        <p class="text-sm text-dim">Loading…</p>
    {:else if links.length === 0}
        <p class="text-sm text-dim">Not mentioned anywhere you can see.</p>
    {:else}
        {#each links as link (link.docType + link.recordId)}
            <div class="row">
                <span class="min-w-0 flex-1"><RefChip type={link.recordType} id={link.recordId} title={link.title} /></span>
                <span class="text-xs text-dim">{link.docLabel}</span>
            </div>
        {/each}
    {/if}
</Card>
