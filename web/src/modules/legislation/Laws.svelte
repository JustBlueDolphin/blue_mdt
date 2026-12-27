<script>
    // Enacted laws (public). In the MDT and the civilian portal.
    import { throttledReload } from '$lib/reload.js'
    import { call, onPush } from '$lib/api.js'
    import { ago, dateTime } from '$lib/format.js'
    import { open, router } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { LAW_STATUS } from './util.js'

    let query = $state('')
    let table = $state()

    const columns = $derived(router.dock ? [
        { key: 'title', label: 'Law' },
        { key: 'status', label: 'Status', width: '150px' },
    ] : [
        { key: 'title', label: 'Law' },
        { key: 'status', label: 'Status', width: '190px' },
        { key: 'version', label: 'Version', width: '105px', align: 'right' },
        { key: 'charges', label: 'Charges', width: '105px', align: 'right' },
        { key: 'updatedAt', label: 'Changed', width: '150px' },
    ])

    const load = ({ page, perPage }) => call('legislation.laws', { page, perPage, query })

    $effect(() => {
        const reload = throttledReload(() => table?.reload())
        const off = onPush('laws.changed', reload)
        return () => { off(); reload.cancel() }
    })
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Laws</h1>
        <SearchInput bind:value={query} placeholder="Law title" class="w-72 max-w-full" delay={200} onsearch={() => table?.reload(1)} />
    </header>

    <DataTable bind:this={table} {columns} {load} class="[&_table]:min-w-0!" onrowclick={(row) => open('law', { id: row.id })}
        empty={query ? 'No laws match. Try another title.' : 'No laws have been enacted.'}>
        {#snippet cell(row, column)}
            {#if column.key === 'title'}
                <p class="text-[15px] font-semibold wrap-anywhere">{row.title}</p>
                {#if router.dock}
                    <p class="sub">
                        <span>{row.version ? `Version ${row.version}` : 'No current version'}</span>
                        <span>{row.charges} {row.charges === 1 ? 'charge' : 'charges'}</span>
                        <span>Changed {ago(row.updatedAt)}</span>
                    </p>
                {/if}
                {#if row.pending}<p class="sub">Version {row.pending.version} takes effect {dateTime(row.pending.effectiveAt)}</p>{/if}
            {:else if column.key === 'status'}
                <Badge status={LAW_STATUS[row.status] ?? { label: row.status, tone: 'grey' }} />
            {:else if column.key === 'version'}
                <span class="tabular-nums">{row.version ?? 'None'}</span>
            {:else if column.key === 'charges'}
                <span class="tabular-nums">{row.charges}</span>
            {:else if column.key === 'updatedAt'}
                <span class="text-muted">{ago(row.updatedAt)}</span>
            {/if}
        {/snippet}
    </DataTable>
</div>
