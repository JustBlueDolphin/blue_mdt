<script>
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, onPush } from '$lib/api.js'
    import { ago, date } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { open, router } from '$lib/router.svelte.js'
    import { can, department, session } from '$lib/session.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import NewBulletin from './NewBulletin.svelte'
    import { labelOf, loadMeta } from './common.js'

    let { tab } = $props()
    let meta = $state(null)
    let category = $state('')
    let query = $state('')
    let expired = $state(false)
    let creating = $state(false)
    let table = $state()
    let unread = $state.raw(new Set())

    const columns = $derived([
        { key: 'title', label: 'Bulletin' },
        ...(router.dock ? [] : [
            { key: 'category', label: 'Category', width: '180px' },
            { key: 'posted', label: 'Posted', width: '190px' },
            { key: 'expires', label: 'Expires', width: '160px' },
        ]),
    ])

    const load = ({ page, perPage }) => call('bulletins.list', { page, perPage, category, query, expired })

    $effect(() => {
        loadMeta(true).then((m) => (meta = m)).catch(() => {})
    })

    // Only the dashboard supplies unread IDs. It returns a short list, so absence never means "read".
    $effect(() => {
        const generation = session.generation
        unread = new Set()
        if (router.active !== tab.key || !session.modules.includes('dashboard') || !can('dashboard.view')) return
        let request = 0
        async function refresh() {
            const id = ++request
            try {
                const groups = await call('dashboard.work', { since: session.since })
                if (generation !== session.generation || id !== request) return
                const group = Array.isArray(groups) && groups.find((g) => g.type === 'bulletin')
                unread = new Set(group?.items?.map((item) => item.id))
            } catch {
                if (id === request) unread = new Set()
            }
        }
        refresh()
        const reload = throttledReload(refresh, 1000)
        const offs = [onPush('dashboard.refresh', reload), onPush('bulletins.changed', reload), onPush('policy.changed', reload)]
        return () => {
            request++
            offs.forEach((off) => off())
            reload.cancel()
        }
    })

    $effect(() => {
        const reload = throttledReload(() => table?.reload(), 1000)
        const offs = [onPush('bulletins.changed', reload), onPush('policy.changed', reload)]
        return () => {
            offs.forEach((off) => off())
            reload.cancel()
        }
    })
</script>

<div data-mdt-list class="page">
    <header class="card head">
        <h1 class="flex-1">Bulletins</h1>
        <label class="label flex items-center gap-2">Show expired <Toggle checked={expired} onchange={(v) => (expired = v)} /></label>
        <label>
            <span class="sr-only">Search bulletin titles</span>
            <SearchInput bind:value={query} placeholder="Search titles" class="w-72" delay={200} onsearch={() => table?.reload(1)} />
        </label>
        {#if meta?.create.bulletins.length}
            <Button onclick={() => (creating = true)}><Icon name="plus" size={16} /> New bulletin</Button>
        {/if}
        {#if meta}
            <div class="flex w-full">
                <Chips options={meta.bulletinCategories} value={category || null} onchange={(v) => (category = v ?? '')} />
            </div>
        {/if}
    </header>

    <DataTable bind:this={table} {columns} {load} perPage={20} key={`${category}:${expired}`} onrowclick={(row) => open('bulletin', { id: row.id })}
        empty={query || category ? 'No matching bulletins. Try another title or category.' : expired ? 'No bulletins on the board.' : 'No current bulletins. Turn on Show expired to see older posts.'}>
        {#snippet cell(row, column)}
            {#if column.key === 'title'}
                <p class="flex flex-wrap items-center gap-2 text-[15px]">
                    <span class="wrap-anywhere" class:font-bold={row.pinned || unread.has(row.id)} class:font-semibold={!row.pinned && !unread.has(row.id)}>{row.title}</span>
                    {#if row.pinned}<Badge status={{ label: 'Pinned', tone: 'amber' }} />{/if}
                    {#if unread.has(row.id)}<Badge status={{ label: 'Unread', tone: 'blue' }} />{/if}
                    <Visibility value={row.visibility} />
                </p>
                {#if row.excerpt}<p class="mt-1 line-clamp-2 wrap-anywhere text-sm text-muted">{row.excerpt}</p>{/if}
                {#if router.dock}
                    <p class="sub">
                        <Dept of={department(row.department)} />
                        <span>{labelOf(meta?.bulletinCategories, row.category)}</span>
                        <span>{row.authorName ?? 'Unknown'}</span><span>{ago(row.at)}</span>
                        {#if row.expiresAt}<span class:text-danger={row.expired}>{row.expired ? 'Expired' : 'Until'} {date(row.expiresAt)}</span>{/if}
                    </p>
                {/if}
            {:else if column.key === 'category'}
                <p>{labelOf(meta?.bulletinCategories, row.category)}</p>
                <p class="sub"><Dept of={department(row.department)} /></p>
            {:else if column.key === 'posted'}
                <p class="text-muted">{ago(row.at)}</p>
                <p class="sub wrap-anywhere">{row.authorName ?? 'Unknown'}</p>
            {:else if column.key === 'expires'}
                {#if row.expired}<Badge status={{ label: 'Expired', tone: 'red' }} />{/if}
                <p class={row.expiresAt ? 'text-muted' : 'text-dim'}>{row.expiresAt ? date(row.expiresAt) : 'Never'}</p>
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if creating && meta}
    <NewBulletin {meta} onclose={() => (creating = false)} />
{/if}

<style>
    /* The docked table puts secondary fields under each name. */
    :global(.narrow) .page :global(table) { min-width: 0; }
</style>
