<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { router } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Select from '$lib/components/Select.svelte'
    import { labels, money, taxes } from './common.js'

    let { home } = $props()
    const kinds = ['budget', 'extra', 'wages', 'vehicles', 'grant', 'fine', 'court', 'radar', 'fee', ...taxes, 'other', 'seed', 'admin']
        .map((value) => ({ value, label: labels[value] }))
    const columns = [
        { key: 'at', label: 'When' }, { key: 'kind', label: 'Type' }, { key: 'reason', label: 'Entry' },
        { key: 'in', label: 'In', align: 'right' }, { key: 'out', label: 'Out', align: 'right' },
    ]
    const visibleColumns = $derived(router.dock ? columns.filter(c => c.key !== 'at' && c.key !== 'kind') : columns)
    let table = $state()
    let account = $state(null)
    let kind = $state(null)
    let from = $state('')
    let to = $state('')
    const job = $derived(home.accounts.some((item) => item.value === account) ? account : home.accounts[0]?.value)
    const stamp = (day, time) => day ? new Date(day + 'T' + time).getTime() / 1000 : undefined
    function load(query) {
        return call('budget.books', { ...query, job, kind: kind ?? undefined, from: stamp(from, '00:00:00'), to: stamp(to, '23:59:59') })
    }
    $effect(() => {
        home
        untrack(() => table?.reload())
    })
</script>

<div class="flex flex-wrap items-end gap-3">
    <Select label="Account" class="w-56" options={home.accounts} value={job} onchange={(value) => account = value} disabled={home.accounts.length === 1} />
    <Select label="Type" class="w-44" options={kinds} placeholder="All entries" bind:value={kind} />
    <TextField label="From" type="date" bind:value={from} />
    <TextField label="To" type="date" bind:value={to} />
    <Button variant="subtle" onclick={() => { kind = null; from = to = '' }}>Clear filters</Button>
</div>
{#key job}
    <DataTable class="min-h-60! [&_table]:min-w-0!" bind:this={table} columns={visibleColumns} {load} key={[kind, from, to].join('/')} empty="No entries for this account and period.">
        {#snippet cell(row, column)}
            {#if column.key === 'at'}
                <span class="text-muted">{dateTime(row.at)}</span>
            {:else if column.key === 'kind'}
                {labels[row.kind] ?? row.kind}
            {:else if column.key === 'reason'}
                <p class="max-w-96 break-words text-[15px] font-semibold">{row.reason || 'No reason given'}</p>
                <p class="sub max-w-96 break-words">
                    {#if router.dock}<span>{labels[row.kind] ?? row.kind}</span><span>{dateTime(row.at)}</span>{/if}
                    {#if row.name}<span>{row.name}</span>{/if}
                </p>
            {:else if column.key === row.direction}
                <span class="font-semibold tabular-nums">{money(row.amount)}</span>
            {/if}
        {/snippet}
    </DataTable>
{/key}
