<script>
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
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
    import NewRecord from './NewRecord.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { kindOptions, REPORT_KINDS, REPORT_STATUS, reportStatusOptions, trafficStop, watchRecords } from './common.js'

    let { tab } = $props()
    let tag = $state(null)
    let linkVersion = $state(0)
    let nextLink = 0
    let query = $state('')
    const statuses = $derived(reportStatusOptions())
    let selectedStatus = $state(null)
    const status = $derived(statuses.some(option => option.value === selectedStatus) ? selectedStatus : null)
    let kind = $state(null)
    let mine = $state(false)
    let week = $state(false)
    let creating = $state(false)
    let table = $state()

    let width = $state(0)
    const compact = $derived(width && width<885)
    const columns = $derived([
        { key: 'number', label: 'Number', width: '90px' },
        { key: 'title', label: 'Report' },
        { key: 'suspects', label: 'Suspects', width: '220px' },
        { key: 'status', label: 'Status', width: '170px' },
        { key: 'created', label: 'Written', width: '170px' },
    ].filter(c => !compact || (width>=545 ? !['suspects','created'].includes(c.key) : ['title'].includes(c.key))))

    const load = ({ page, perPage }) => call('records.reports.list', { page, perPage, query, status, kind, mine, tag, week })

    function resetFilters(link = {}) {
        query = ''
        selectedStatus = kind = null
        mine = false
        week = link.week === true
        tag = link.tag ?? null
        linkVersion = ++nextLink
    }
    $effect.pre(() => {
        const link = consumeIntent(tab?.key)
        if (link?.week) resetFilters({ week: true })
        else if (link?.tag && can('tags.view')) resetFilters({ tag: link.tag })
    })
    $effect(() => watchRecords('report', () => table?.reload()))
</script>

<div class="page reports-page" bind:clientWidth={width}>
    <header class="card head">
        <div class="report-heading">
            <h1>Reports</h1>
            <p class="facts">{mine ? 'My reports' : 'All accessible reports'}{week ? ' · Last 7 days' : ''}</p>
        </div>
        <div class="report-buttons">
            {#if can('reports.create')}
                {#if !website}<Button variant="subtle" onclick={trafficStop}><Icon name="car" size={16} /> Traffic stop</Button>{/if}
                <Button onclick={() => (creating = true)}><Icon name="plus" size={16} /> New report</Button>
            {/if}
        </div>
    </header>
    <div class="report-filters">
        <SearchInput bind:value={query} placeholder={can('vehicle.view') ? 'Title, location, plate or number' : 'Title, location or number'} class="report-input" delay={200} onsearch={() => table?.reload(1)} />
        <select aria-label="Report status" value={status ?? ''} onchange={event => selectedStatus = event.currentTarget.value || null} data-no-draft>
            <option value="">All statuses</option>
            {#each statuses as s}<option value={s.value}>{s.label}</option>{/each}
        </select>
        <select aria-label="Report type" bind:value={kind} data-no-draft>
            <option value={null}>All report types</option>
            {#each kindOptions as k}<option value={k.value}>{k.label}</option>{/each}
        </select>
        {#if can('tags.view')}
            <select aria-label="Filter reports by tag" bind:value={tag} data-no-draft>
                <option value={null}>Any tag</option>
                {#each tags.all as item (item.id)}<option value={item.id}>{item.name}</option>{/each}
            </select>
        {/if}
        <label class="label flex items-center gap-2">Only mine <Toggle checked={mine} onchange={(v) => (mine = v)} /></label>
        {#if query || status || tag || kind || mine || week}
            <button class="clear-filters" onclick={() => resetFilters()}>Reset</button>
        {/if}
    </div>

    <DataTable bind:this={table} {columns} {load} key={`${status}:${kind}:${mine}:${tag}:${linkVersion}`} onrowclick={(row) => open('report', { id: row.id })} empty="No reports found.">
        {#snippet cell(row, column)}
            {#if column.key === 'number'}
                <span class="font-semibold text-muted">#{row.number}</span>
            {:else if column.key === 'title'}
                {#if compact && width<545}
                    <div class="compact-report"><span>#{row.number}</span><Badge status={REPORT_STATUS[row.status]} /></div>
                {/if}
                <p class="flex items-center gap-2 text-[15px] font-semibold break-words">{row.title} <Visibility value={row.visibility} /></p>
                <p class="sub">
                    <span>{REPORT_KINDS[row.kind] ?? row.kind}</span>
                    {#if row.vehiclePlate && can('vehicle.view')}<span>{row.vehiclePlate}</span>{/if}
                    {#if row.location}<span>{row.location}</span>{/if}
                    <Dept of={row.department} />
                    <TagList ids={row.tags ?? []} />
                    {#if compact}<span>{ago(row.created)}</span>{/if}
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
