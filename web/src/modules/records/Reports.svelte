<script>
    import { Button, Toggle } from '$kit'
    import { website } from '$lib/browser.js'
    import { call } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { open, consumeIntent } from '$lib/router.svelte.js'
    import { tags } from '$lib/tags.svelte.js'
    import { can } from '$lib/session.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import TagList from './TagList.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import NewRecord from './NewRecord.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { kindOptions, REPORT_KINDS, REPORT_STATUS, statusOptions, trafficStop, watchRecords } from './common.js'

    let { tab } = $props()
    let tag = $state(null)
    let linkVersion = $state(0)
    let nextLink = 0
    let query = $state('')
    let status = $state(null)
    let kind = $state(null)
    let mine = $state(false)
    let creating = $state(false)
    let table = $state()

    const columns = [
        { key: 'number', label: 'Number', width: '90px' },
        { key: 'title', label: 'Report' },
        { key: 'suspects', label: 'Suspects', width: '220px' },
        { key: 'status', label: 'Status', width: '170px' },
        { key: 'created', label: 'Written', width: '170px' },
    ]

    const load = ({ page, perPage }) => call('records.reports.list', { page, perPage, query, status, kind, mine, tag })

    $effect(() => {
        const link = consumeIntent(tab?.key)
        if (link?.tag && can('tags.view')) {
            query = ''
            status = kind = null
            mine = false
            tag = link.tag
            linkVersion = ++nextLink
        }
    })
    $effect(() => watchRecords('report', () => table?.reload()))
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Reports</h1>
        <label class="label flex items-center gap-2">Only mine <Toggle checked={mine} onchange={(v) => (mine = v)} /></label>
        <SearchInput bind:value={query} placeholder={can('vehicle.view') ? 'Title, location, plate or number' : 'Title, location or number'} class="w-72" delay={200} onsearch={() => table?.reload(1)} />
        {#if can('reports.create')}
            {#if !website}<Button variant="subtle" onclick={trafficStop}><Icon name="car" size={16} /> Traffic stop</Button>{/if}
            <Button onclick={() => (creating = true)}><Icon name="plus" size={16} /> New report</Button>
        {/if}
        <div class="flex w-full flex-wrap gap-3">
            <Chips options={statusOptions(REPORT_STATUS)} value={status} onchange={(v) => (status = v)} />
            <Chips options={kindOptions} value={kind} all="Any type" onchange={(v) => (kind = v)} />
            {#if can('tags.view')}
                <select aria-label="Filter reports by tag" bind:value={tag} data-no-draft class="h-8 max-w-52 px-2 text-sm">
                    <option value={null}>Any tag</option>
                    {#each tags.all as item (item.id)}<option value={item.id}>{item.name}</option>{/each}
                </select>
            {/if}
        </div>
    </header>

    <DataTable bind:this={table} {columns} {load} key={`${status}:${kind}:${mine}:${tag}:${linkVersion}`} onrowclick={(row) => open('report', { id: row.id })} empty="No reports found.">
        {#snippet cell(row, column)}
            {#if column.key === 'number'}
                <span class="font-semibold text-muted">#{row.number}</span>
            {:else if column.key === 'title'}
                <p class="flex items-center gap-2 text-[15px] font-semibold break-words">{row.title} <Visibility value={row.visibility} /></p>
                <p class="sub">
                    <span>{REPORT_KINDS[row.kind] ?? row.kind}</span>
                    {#if row.vehiclePlate && can('vehicle.view')}<span>{row.vehiclePlate}</span>{/if}
                    {#if row.location}<span>{row.location}</span>{/if}
                    <Dept of={row.department} />
                    <TagList ids={row.tags ?? []} />
                </p>
            {:else if column.key === 'suspects'}
                <div class="flex flex-wrap gap-1">
                    {#each row.suspects ?? [] as cid (cid)}<RefChip type="person" id={cid} />{:else}<span class="text-dim">None</span>{/each}
                </div>
            {:else if column.key === 'status'}
                <Badge status={REPORT_STATUS[row.status]} />
            {:else if column.key === 'created'}
                <p class="text-muted">{ago(row.created)}</p>
                <p class="sub break-words">{row.authorName ?? ''}</p>
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if creating}<NewRecord type="report" onclose={() => (creating = false)} />{/if}
