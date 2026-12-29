<script>
    import { Button } from '$kit'
    import { call, onPush, WARRANT_STATUS } from './api.js'
    import { consumeIntent, open } from '$lib/router.svelte.js'
    import { ago, dateTime } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { can, session } from '$lib/session.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import ChargeForm from './ChargeForm.svelte'
    import { warrantRights } from './negotiations.js'

    let { tab } = $props()
    let status = $state('open')
    let linkVersion = $state(0)
    let nextLink = 0
    $effect.pre(() => {
        if (consumeIntent(tab?.key)?.open) {
            status = 'open'
            linkVersion = ++nextLink
        }
    })
    let creating = $state(false)
    let table = $state()
    const rights = $derived(warrantRights(session.me, can))
    const canStart = $derived(can('people.view') && (rights.warrant || rights.askWarrant))
    const columns = [
        { key: 'title', label: 'Warrant' },
        { key: 'citizenid', label: 'Citizen', width: '260px' },
        { key: 'status', label: 'Status', width: '180px' },
        { key: 'expires_at', label: 'Expires', width: '200px' },
    ]
    const options = ['open', 'requested', 'denied', 'served', 'expired', 'closed'].map((value) => ({ value, label: WARRANT_STATUS[value].label }))

    $effect(() => {
        const refresh = throttledReload(() => table?.reload())
        const stop = onPush('people.changed', refresh)
        return () => { stop(); refresh.cancel() }
    })
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Warrants</h1>
        {#if canStart}<Button onclick={() => (creating = true)}><Icon name="plus" size={16} /> New warrant</Button>{/if}
        <div class="flex w-full"><Chips {options} value={status} onchange={(v) => (status = v)} /></div>
    </header>
    <DataTable bind:this={table} key={status + ':' + linkVersion} {columns} load={(p) => call('people.records', { ...p, kind: 'warrant', status })} onrowclick={(row) => open('people-warrant', { id: row.id })}
        empty={status === 'requested' ? 'No warrant waits for a judge.' : 'No warrants here that you may read.'}>
        {#snippet cell(row, column)}
            {@const state = row.display_status ?? row.status}
            {#if column.key === 'title'}
                <p class="text-[15px] font-semibold">{row.title}</p>
                <p class="sub">
                    <span>{row.scope ? 'Search warrant' : 'Arrest warrant'}</span>
                    {#if state === 'requested' && row.asked_name}<span>Asked by {row.asked_name}, {ago(row.created_at)}</span>
                    {:else}<span>{dateTime(row.created_at)}</span>{/if}
                </p>
            {:else if column.key === 'citizenid'}
                {#if row.citizenid}<RefChip type="person" id={row.citizenid} />{:else}<span class="text-dim">Restricted</span>{/if}
            {:else if column.key === 'status'}<Badge status={WARRANT_STATUS[state]} />
            {:else if state === 'requested'}<span class="text-muted">{row.hours} hours once signed</span>
            {:else if state === 'denied'}<span class="text-dim">Never signed</span>
            {:else}<span class="text-muted">{dateTime(row.expires_at)}</span>{/if}
        {/snippet}
    </DataTable>
</div>

{#if creating && canStart}<ChargeForm kind="warrant" {rights} onclose={() => (creating = false)} onsaved={({ id }) => { creating = false; open('people-warrant', { id }) }} />{/if}
