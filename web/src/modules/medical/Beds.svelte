<script>
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { router } from '$lib/router.svelte.js'
    import { dateTime, ago } from '$lib/format.js'
    import { toast } from '$lib/ui.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { explain } from './common.js'

    let { tab, select, navigation } = $props()
    let rows = $state(null), error = $state(''), taking = $state(false)
    let token = 0
    async function refresh() {
        const request = ++token
        try {
            const response = await call('medical.beds')
            if (request !== token) return
            rows = Array.isArray(response.rows) ? response.rows : []
            error = ''
        } catch (err) {
            if (request === token) { rows = null; error = explain(err) }
        }
    }
    async function take(row) {
        if (taking) return
        taking = true
        const id = row.patient.citizenid
        try {
            await call('medical.open', { id })
            await call('medical.stay', { id, hospital: row.hospital, index: row.index, since: row.since })
            toast('Stay recorded for ' + row.patient.name + '.', 'success')
        } catch (err) { toast(explain(err), 'error') }
        finally { taking = false; refresh() }
    }
    $effect(() => {
        if (router.active !== tab.key) return
        refresh()
        const timer = setInterval(refresh, 8000)
        const stop = onPush('policy.changed', refresh)
        return () => { clearInterval(timer); stop(); token++ }
    })
</script>

<div class="page scroll">
    <header class="card head">
        <h1 class="mr-auto">Hospital beds</h1>
        <span class="min-w-28 flex-1 basis-28 text-right text-[13px] text-muted">Dispatch updates every 8 seconds</span>
        <Button variant="subtle" onclick={refresh}>Refresh</Button>
        {@render navigation()}
    </header>

    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
    {:else if !rows}
        <p class="text-sm text-dim">Checking beds…</p>
    {:else}
        <div class="hospitals">
            {#each [...new Set(rows.map(r => r.hospital))] as hospital (hospital)}
                {@const beds = rows.filter(r => r.hospital === hospital)}
                {@const free = beds.filter(b => !b.occupied)}
                <Card title={beds[0].label} count={free.length + ' of ' + beds.length + ' free'}>
                    {#each beds.filter(b => b.occupied) as row (row.index)}
                        <div class="row">
                            {#if row.patient}
                                <button class="flex min-w-0 flex-1 items-center gap-2 text-left" onclick={() => select(row.patient.citizenid)}>
                                    <span class="min-w-0 flex-1 break-words">
                                        <span class="text-sm font-semibold"><span class="mr-2 text-muted">Bed {row.index}</span>{row.patient.name}</span>
                                        <span class="sub">
                                            <span>{dateTime(row.since)}</span><span>{ago(row.since)}</span>
                                            <span>{row.clinician ?? 'Unassigned'}</span>
                                        </span>
                                    </span>
                                    <Icon name="right" size={14} class="text-dim" />
                                </button>
                                {#if can('medical.treat')}<Button size="sm" variant="subtle" disabled={taking} onclick={() => take(row)}>Take care</Button>{/if}
                            {:else}
                                <span class="flex-1 text-sm font-semibold">Bed {row.index}</span>
                                <Badge status={{ label: 'Occupied', tone: 'grey' }} />
                                <span class="text-[13px] text-muted">Restricted</span>
                            {/if}
                        </div>
                    {/each}
                    {#if free.length}
                        <div class="row">
                            <Badge status={{ label: 'Free', tone: 'green' }} />
                            <span class="text-sm text-muted">{free.length === 1 ? 'Bed' : 'Beds'} {free.map(b => b.index).join(', ')}</span>
                        </div>
                    {/if}
                </Card>
            {:else}
                <p class="text-sm text-dim">No hospitals on the dispatch board.</p>
            {/each}
        </div>
    {/if}
</div>

<style>
    .hospitals {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 360px), 1fr));
        align-items: start;
        gap: var(--column-gap);
    }
</style>
