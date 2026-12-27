<script>
    import { call } from './api.js'
    import { open } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'

    let query = $state('')
    let table = $state()
    const columns = [{ key: 'name', label: 'Citizen' }, { key: 'citizenid', label: 'Citizen ID', width: '240px' }, { key: 'dob', label: 'Date of birth', width: '200px' }]
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Citizens</h1>
        <SearchInput bind:value={query} placeholder="Name, citizen ID, phone or fingerprint" class="w-[420px] max-w-full" onsearch={() => table?.reload(1)} />
    </header>
    <DataTable bind:this={table} {columns} load={(p) => call('people.search', { ...p, query })} rowKey="citizenid" onrowclick={(row) => open('person', { id: row.citizenid })} empty="No citizens found.">
        {#snippet cell(row, column)}
            {#if column.key === 'name'}<span class="text-[15px] font-semibold">{row.name}</span>
            {:else}<span class="text-muted">{row[column.key] ?? 'Unknown'}</span>{/if}
        {/snippet}
    </DataTable>
</div>
