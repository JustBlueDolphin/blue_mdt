<script>
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import { can } from '$lib/session.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import NewRecord from './NewRecord.svelte'
    import TagList from './TagList.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { CASE_STATUS, PRIORITY, statusOptions, watchRecords } from './common.js'

    let query = $state('')
    let status = $state(null)
    let priority = $state(null)
    let mine = $state(false)
    let creating = $state(false)
    let table = $state()

    const columns = [
        { key: 'number', label: 'Number', width: '90px' },
        { key: 'title', label: 'Case' },
        { key: 'lead', label: 'Lead', width: '200px' },
        { key: 'priority', label: 'Priority', width: '120px' },
        { key: 'status', label: 'Status', width: '120px' },
        { key: 'updated', label: 'Updated', width: '120px' },
    ]

    const load = ({ page, perPage }) => call('records.cases.list', { page, perPage, query, status, priority, mine, closed: status === 'closed' })

    $effect(() => watchRecords('case', () => table?.reload()))
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Cases</h1>
        <label class="label flex items-center gap-2">Assigned to me <Toggle checked={mine} onchange={(v) => (mine = v)} /></label>
        <SearchInput bind:value={query} placeholder="Title or number" class="w-72" delay={200} onsearch={() => table?.reload(1)} />
        {#if can('cases.create')}<Button onclick={() => (creating = true)}><Icon name="plus" size={16} /> New case</Button>{/if}
        <div class="flex w-full flex-wrap gap-3">
            <Chips options={statusOptions(CASE_STATUS)} value={status} all="Not closed" onchange={(v) => (status = v)} />
            <Chips options={statusOptions(PRIORITY)} value={priority} all="Any priority" onchange={(v) => (priority = v)} />
        </div>
    </header>

    <DataTable bind:this={table} {columns} {load} key={`${status}:${priority}:${mine}`} onrowclick={(row) => open('case', { id: row.id })} empty="No cases found.">
        {#snippet cell(row, column)}
            {#if column.key === 'number'}
                <span class="font-semibold text-muted">#{row.number}</span>
            {:else if column.key === 'title'}
                <p class="flex items-center gap-2 text-[15px] font-semibold break-words">{row.title} <Visibility value={row.visibility} /></p>
                <p class="sub">
                    <span>{row.reports} report{row.reports === 1 ? '' : 's'}</span>
                    <Dept of={row.department} />
                    <TagList ids={row.tags ?? []} />
                </p>
            {:else if column.key === 'lead'}
                {#if row.lead}<RefChip type="officer" id={row.lead} />{:else}<span class="text-dim">Nobody</span>{/if}
            {:else if column.key === 'priority'}
                <Badge status={PRIORITY[row.priority]} />
            {:else if column.key === 'status'}
                <Badge status={CASE_STATUS[row.status]} />
            {:else if column.key === 'updated'}
                <span class="text-muted">{ago(row.updated)}</span>
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if creating}<NewRecord type="case" onclose={() => (creating = false)} />{/if}
