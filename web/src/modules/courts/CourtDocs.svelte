<script>
    // Court documents the viewer may see: filters by type, status and case, "mine" for parties.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { throttledReload } from '$lib/reload.js'
    import { call, onPush } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import { can } from '$lib/session.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import FileDoc from './FileDoc.svelte'
    import { DOC_KINDS, DOC_STATUS, kindLabel } from './util.js'

    let query = $state('')
    let kind = $state(null)
    let status = $state(null)
    let mine = $state(false)
    let table = $state()
    let filing = $state(false)

    const columns = [
        { key: 'title', label: 'Document' },
        { key: 'caseNo', label: 'Case', width: '140px' },
        { key: 'status', label: 'Status', width: '130px' },
        { key: 'updatedAt', label: 'Changed', width: '132px' },
    ]
    const statuses = Object.entries(DOC_STATUS).map(([value, s]) => ({ value, label: s.label }))

    const load = ({ page, perPage }) => call('courts.docs', { page, perPage, query, kind, status, mine })

    $effect(() => {
        const reload = throttledReload(() => table?.reload())
        const off = onPush('courts.changed', reload)
        return () => { off(); reload.cancel() }
    })
</script>

<div class="page">
    <div class="card head">
        <h1 class="flex-1">Court documents</h1>
        <label class="label flex items-center gap-2">Only mine <Toggle checked={mine} onchange={(v) => (mine = v)} /></label>
        <Select bind:value={kind} placeholder="Any type" options={DOC_KINDS} class="w-48" />
        <SearchInput bind:value={query} placeholder="Title, number or case" class="w-64" onsearch={() => table?.reload(1)} />
        {#if can('court.create')}<Button onclick={() => (filing = true)}><Icon name="plus" size={16} /> File</Button>{/if}
        <div class="flex w-full flex-wrap items-center gap-3">
            <Chips options={statuses} value={status} onchange={(v) => (status = v)} />
            {#if kind || status}<Button size="sm" variant="subtle" onclick={() => { kind = null; status = null }}>Clear</Button>{/if}
        </div>
    </div>

    <DataTable bind:this={table} {columns} {load} key={`${kind}:${status}:${mine}`} onrowclick={(row) => open('court-doc', { id: row.id })} empty="No court documents here.">
        {#snippet cell(row, column)}
            {#if column.key === 'title'}
                <p class="text-[15px] font-semibold">{row.title} <Visibility value={row.visibility} /></p>
                <p class="sub"><span>{kindLabel(row.kind)}</span><span>{row.id}</span>{#if row.filedBy}<span>{row.filedBy}</span>{/if}</p>
            {:else if column.key === 'caseNo'}
                <span class="text-sm">{row.caseNo ?? 'Not set'}</span>
            {:else if column.key === 'status'}
                <Badge status={DOC_STATUS[row.status]} />
            {:else if column.key === 'updatedAt'}
                <span class="text-sm text-muted whitespace-nowrap">{ago(row.updatedAt)}</span>
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if filing}<FileDoc onclose={() => (filing = false)} />{/if}
