<script>
    import { Button } from '$kit'
    import { call, errorText } from './api.js'
    import { open } from '$lib/router.svelte.js'
    import { can } from '$lib/session.svelte.js'
    import { dateTime } from '$lib/format.js'
    import Card from '$lib/components/Card.svelte'

    let { id, refresh = 0 } = $props()
    const KINDS = {
        report: { label: 'Report', open: (e) => open('report', { id: e.id }) },
        warrant: { label: 'Warrant', open: (e) => open('people-warrant', { id: e.id }) },
        sentence: { label: 'Sentence', open: (e) => open('people-sentence', { id: e.id }) },
        vehicle: { label: 'Vehicle', open: (e) => open('vehicle', { plate: e.id }) },
        licence: { label: 'Licence' },
    }
    const SHORT = 8
    let events = $state(null), error = $state(null), all = $state(false)

    async function load(person, live) {
        try {
            const next = await call('people.timeline', { id: person })
            if (live()) { events = next; error = null }
        } catch (err) { if (live()) error = errorText(err) }
    }
    $effect(() => {
        refresh
        let current = true
        load(id, () => current)
        return () => (current = false)
    })
</script>

<Card title="Time line" count={events?.length ?? null}>
    {#if error}<p class="text-sm text-danger">{error}</p>
    {:else if !events}<p class="text-sm text-dim">Loading…</p>
    {:else}
        {#each all ? events : events.slice(0, SHORT) as event, i (i)}
            {@const kind = KINDS[event.kind]}
            {@const opens = kind.open && (event.kind !== 'vehicle' || can('vehicle.view'))}
            <svelte:element this={opens ? 'button' : 'div'} class="row" onclick={opens ? () => kind.open(event) : undefined} role={opens ? undefined : 'listitem'}>
                <span class="min-w-0 flex-1">
                    <span class="block truncate text-sm font-semibold first-letter:uppercase" title={event.title}>{event.title}</span>
                    <span class="sub"><span>{dateTime(event.at)}</span>{#if event.note}<span class="first-letter:uppercase">{event.note}</span>{/if}</span>
                </span>
                <span class="kind">{kind.label}</span>
            </svelte:element>
        {:else}<p class="text-sm text-dim">Nothing on file that you may read.</p>{/each}
        {#if events.length > SHORT}<div><Button size="sm" variant="subtle" onclick={() => (all = !all)}>{all ? 'Show the latest' : `Show all ${events.length}`}</Button></div>{/if}
    {/if}
</Card>

<style>
    .kind {
        flex: none;
        font-size: 13px;
        color: var(--text-dim);
    }
</style>
