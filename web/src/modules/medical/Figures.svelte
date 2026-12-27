<script>
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import Card from '$lib/components/Card.svelte'
    import { explain, parts, money } from './common.js'

    let { navigation } = $props()
    let data = $state(null), error = $state('')
    let token = 0
    const ranked = $derived(Object.entries(data?.counts ?? {}).filter(([, count]) => count > 0).sort((a, b) => b[1] - a[1]))
    async function refresh() {
        const request = ++token
        try {
            const response = await call('medical.stats')
            if (request !== token) return
            if (!Array.isArray(response.daily)) response.daily = []
            data = response
            error = ''
        } catch (err) {
            if (request === token) { error = explain(err); data = null }
        }
    }
    $effect(() => {
        refresh()
        return onPush('policy.changed', refresh)
    })
    const today = $derived(data?.daily.find(d => Number(d.daysAgo) === 0))
</script>

<div class="page">
    <header class="card head">
        <h1 class="mr-auto">Service figures</h1>
        <span class="min-w-28 flex-1 basis-28 text-right text-[13px] text-muted">EMS and hospital, last 7 days</span>
        <Button variant="subtle" onclick={refresh}>Refresh</Button>
        {@render navigation()}
    </header>

    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
    {:else if data}
        <div class="stats grid shrink-0 grid-cols-4 gap-3">
            {#each [
                [today?.patients ?? 0, 'Patients', 'Today'],
                [today?.visits ?? 0, 'Visits', 'Today'],
                [data.bills, 'Open bills', 'All dates'],
                [money(data.amount), 'Outstanding', 'All dates'],
            ] as [value, label, hint]}
                <div class="card figure flex-wrap gap-y-1">
                    <span class="value break-words">{value}</span>
                    <span class="min-w-0">
                        <span class="block text-[15px] font-semibold">{label}</span>
                        <span class="block text-[13px] text-dim">{hint}</span>
                    </span>
                </div>
            {/each}
        </div>
        <div class="cols">
            <div class="wide">
                <Card title="Daily care">
                    <table class="w-full text-right text-sm tabular-nums">
                        <thead class="h-9 text-[13px] text-muted">
                            <tr><th class="text-left">Day</th><th>Patients</th><th>Visits</th><th>Average time</th></tr>
                        </thead>
                        <tbody>
                            {#each [0,1,2,3,4,5,6] as n}
                                {@const day = data.daily.find(d => Number(d.daysAgo) === n)}
                                <tr class="border-t border-line">
                                    <th scope="row" class="py-2 text-left">{n === 0 ? 'Today' : n === 1 ? 'Yesterday' : n + ' days ago'}</th>
                                    <td>{day?.patients ?? 0}</td>
                                    <td>{day?.visits ?? 0}</td>
                                    <td>{day?.minutes ? day.minutes + ' min' : 'Not recorded'}</td>
                                </tr>
                            {/each}
                        </tbody>
                    </table>
                    <p class="text-[13px] text-dim">Average time includes only visits with treatment minutes recorded.</p>
                </Card>
            </div>
            <div>
                <Card title="Most common injuries">
                    {#each ranked.slice(0, 5) as [part, count] (part)}
                        <div class="mb-2">
                            <div class="mb-2 flex justify-between text-sm"><span>{parts[part]}</span><strong>{count}</strong></div>
                            <div class="h-1.5 rounded-sm bg-card-hover">
                                <div class="h-full rounded-sm bg-[var(--tone-blue)]" style:width={100 * count / ranked[0][1] + '%'}></div>
                            </div>
                        </div>
                    {:else}
                        <p class="text-sm text-dim">No injuries recorded in the last 7 days.</p>
                    {/each}
                </Card>
            </div>
        </div>
    {:else}
        <p class="text-sm text-dim">Calculating figures…</p>
    {/if}
</div>

<style>
    :global(.narrow) .stats { grid-template-columns: repeat(2, minmax(0, 1fr)) !important; }
    :global(.narrow) .figure { flex-direction: column; align-items: start; justify-content: center; }
    :global(.narrow) table { min-width: 0 !important; }
</style>
