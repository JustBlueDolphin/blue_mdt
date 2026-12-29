<script>
    // "Mentioned in": documents that reference this record, filtered to what the viewer may open.
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { openRecord } from '../refs.js'
    import { recordType, session } from '../session.svelte.js'
    import Card from './Card.svelte'
    import Icon from './Icon.svelte'

    let { type, id, title = 'Mentioned in' } = $props()

    let links = $state.raw([])
    let next = $state.raw(null)
    let loading = $state(true)
    let error = $state(null)
    let request = 0

    async function load(after) {
        const token = ++request
        loading = true
        error = null
        try {
            const page = await call('refs.backlinks', { type, id: String(id), paged: true, after })
            if (request !== token) return
            const rows = Array.isArray(page.rows) ? page.rows : []
            links = after ? [...links, ...rows] : rows
            next = page.next ?? null
        } catch (err) {
            if (request !== token) return
            links = []
            next = null
            error = errorText(err)
        } finally {
            if (request === token) loading = false
        }
    }

    $effect(() => {
        // Never keep previous pages or late replies across a record or policy change.
        session.generation
        links = []
        next = null
        load()
        return () => { request++ }
    })
</script>

<Card {title} count={next ? `${links.length}+` : error || loading ? null : links.length} open={loading || !!error || links.length > 0}>
    {#each links as link (link.docType + ':' + link.recordId)}
        {@const def = recordType(link.recordType)}
        <button type="button" class="row text-left" disabled={!def?.route} title={link.subtitle ?? link.title}
            onclick={() => openRecord(link.recordType, link.recordId)}>
            <Icon name={def?.icon ?? 'hash'} size={14} />
            <span class="min-w-0 flex-1 truncate text-sm font-semibold">{link.title}</span>
            <span class="text-xs text-dim">{link.docLabel}</span>
        </button>
    {/each}
    {#if loading}
        <p class="text-sm text-dim" role="status">Loading…</p>
    {:else if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <Button variant="subtle" size="sm" onclick={() => load()}>Try again</Button>
    {:else if next}
        <Button variant="subtle" size="sm" onclick={() => load(next)}>Show more mentions</Button>
    {:else if !links.length}
        <p class="text-sm text-dim">Not mentioned anywhere you can see.</p>
    {/if}
</Card>
