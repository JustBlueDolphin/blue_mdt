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
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Lockers from './Lockers.svelte'
    import NewRecord from './NewRecord.svelte'
    import TagList from './TagList.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { EVIDENCE_KINDS, EVIDENCE_STATUS, evidenceKindOptions, statusOptions, watchRecords } from './common.js'

    let query = $state('')
    let status = $state('held')
    let kind = $state(null)
    let mine = $state(false)
    let locker = $state(null)
    let lockers = $state([])
    let manage = $state(false)
    let creating = $state(false)
    let managing = $state(false)
    let table = $state()

    const columns = [
        { key: 'number', label: 'Number', width: '90px' },
        { key: 'title', label: 'Item' },
        { key: 'holder', label: 'Held by', width: '220px' },
        { key: 'status', label: 'Status', width: '140px' },
        { key: 'updated', label: 'Updated', width: '120px' },
    ]

    const load = ({ page, perPage }) => call('records.evidence.list', { page, perPage, query, status, kind, mine, ...(locker ? { locker } : {}) })

    async function loadLockers() {
        try {
            const result = await call('records.lockers.list', {})
            lockers = result.rows ?? []
            manage = result.manage
        } catch {
            lockers = []
        }
    }

    $effect(() => {
        loadLockers()
    })
    $effect(() => watchRecords('evidence', () => table?.reload()))
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Evidence</h1>
        <label class="label flex items-center gap-2">I hold it <Toggle checked={mine} onchange={(v) => { mine = v; if (v) locker = null }} /></label>
        <Select bind:value={locker} placeholder="Any locker" options={lockers.map((l) => ({ value: l.id, label: l.name }))} disabled={mine} class="w-52" />
        <SearchInput bind:value={query} placeholder="Title, serial or number" class="w-72" delay={200} onsearch={() => table?.reload(1)} />
        {#if manage}<Button variant="subtle" onclick={() => (managing = true)}>Lockers</Button>{/if}
        {#if can('evidence.create')}<Button onclick={() => (creating = true)}><Icon name="plus" size={16} /> Log evidence</Button>{/if}
        <div class="flex w-full flex-wrap gap-3">
            <Chips options={statusOptions(EVIDENCE_STATUS)} value={status} onchange={(v) => (status = v)} />
            <Chips options={evidenceKindOptions} value={kind} all="Any type" onchange={(v) => (kind = v)} />
        </div>
    </header>

    <DataTable bind:this={table} {columns} {load} key={`${status}:${kind}:${mine}:${locker}`} onrowclick={(row) => open('evidence_item', { id: row.id })} empty="No evidence found.">
        {#snippet cell(row, column)}
            {#if column.key === 'number'}
                <span class="font-semibold text-muted">#{row.number}</span>
            {:else if column.key === 'title'}
                <p class="flex items-center gap-2 text-[15px] font-semibold break-words">{row.title} <Visibility value={row.visibility} /></p>
                <p class="sub">
                    <span>{EVIDENCE_KINDS[row.kind] ?? row.kind}</span>
                    {#if row.serial}<span>Serial {row.serial}</span>{/if}
                    <Dept of={row.department} />
                    <TagList ids={row.tags ?? []} />
                </p>
            {:else if column.key === 'holder'}
                {#if row.holderName}
                    <span class="flex items-center gap-2"><Icon name={row.holderType === 'locker' ? 'lock' : 'badge'} size={15} class="flex-none text-dim" />{row.holderName}</span>
                {:else}<span class="text-dim">Nobody</span>{/if}
            {:else if column.key === 'status'}
                <Badge status={EVIDENCE_STATUS[row.status]} />
            {:else if column.key === 'updated'}
                <span class="text-muted">{ago(row.updated)}</span>
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if creating}<NewRecord type="evidence" onclose={() => (creating = false)} />{/if}
{#if managing}<Lockers onclose={() => { managing = false; loadLockers() }} />{/if}
