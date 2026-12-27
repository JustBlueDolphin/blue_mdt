<script>
    // Public court records: rulings, verdicts and other filings a court made public. Civilian portal only.
    import { call } from '$lib/api.js'
    import { date } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { DOC_KINDS, DOC_STATUS, kindLabel } from './util.js'

    let query = $state('')
    let kind = $state(null)
    let table = $state()

    const columns = [
        { key: 'title', label: 'Record' },
        { key: 'kind', label: 'Type', width: '170px' },
        { key: 'status', label: 'Status', width: '130px' },
        { key: 'createdAt', label: 'Filed', width: '120px' },
    ]

    const load = ({ page, perPage }) => call('courts.publicDocs', { page, perPage, query, kind })
</script>

<div class="page">
    <div class="card head">
        <h1 class="flex-1">Court records</h1>
        <div class="flex flex-wrap items-center gap-2">
            <Select bind:value={kind} placeholder="Any type" options={DOC_KINDS} class="w-52" />
            <SearchInput bind:value={query} placeholder="Title, number or case" class="w-64" onsearch={() => table?.reload(1)} />
        </div>
    </div>

    <DataTable bind:this={table} {columns} {load} key={String(kind)} onrowclick={(row) => open('court-doc', { id: row.id })} empty="No public court records found.">
        {#snippet cell(row, column)}
            {#if column.key === 'title'}
                <p class="text-[15px] font-semibold">{row.title}</p>
                <p class="sub"><span>{row.id}</span>{#if row.caseNo}<span>{row.caseNo}</span>{/if}</p>
            {:else if column.key === 'kind'}
                <span class="text-sm text-muted">{kindLabel(row.kind)}</span>
            {:else if column.key === 'status'}
                <Badge status={DOC_STATUS[row.status]} />
            {:else if column.key === 'createdAt'}
                <span class="text-sm text-muted">{date(row.createdAt)}</span>
            {/if}
        {/snippet}
    </DataTable>
</div>
