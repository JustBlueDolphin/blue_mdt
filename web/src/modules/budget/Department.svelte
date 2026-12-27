<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import { money, status } from './common.js'
    import Bars from './Bars.svelte'
    import Transfer from './Transfer.svelte'

    let { home, refresh, go } = $props()
    let department = $state(null)
    let error = $state('')
    let asking = $state(false)

    $effect(() => {
        home
        let live = true
        call('budget.department').then((result) => {
            if (live) { department = result; error = '' }
        }).catch((err) => {
            if (live) { error = errorText(err); department = null }
        })
        return () => live = false
    })
</script>

{#if error}
    <div class="flex items-center gap-3">
        <p role="alert" class="text-sm text-danger">{error}</p>
        <Button size="sm" onclick={refresh}>Try again</Button>
    </div>
{:else if !department}
    <p class="text-sm text-dim">Loading…</p>
{:else}
    {#if department.frozen}
        <div class="notice break-words" style="--tone: var(--tone-red)">
            <strong>Account frozen</strong> {department.frozenReason}
            <p>Deposits continue. The treasury covers wages.</p>
        </div>
    {/if}
    <div class="grid shrink-0 grid-cols-3 gap-3">
        {#each [['Account balance', department.balance], ['Per week', department.weekly], ['Next daily payment', department.nextDay]] as [title, value] (title)}
            <div class="card figure flex-wrap gap-y-0">
                <span class="value tabular-nums">{money(value)}</span>
                <span class="text-[15px] font-semibold">{title}</span>
            </div>
        {/each}
    </div>
    <div class="grid shrink-0 grid-cols-2 items-start gap-4 in-[.narrow]:grid-cols-1">
        <Bars title={department.label + ' spending'} rows={department.spending} tone="amber" empty="No spending recorded in the last 7 days." />
        <Card title="Recent requests">
            {#snippet actions()}
                <Button variant="subtle" size="sm" onclick={() => go('requests')}>All requests</Button>
                {#if home.rights.ask}<Button size="sm" disabled={!home.enabled} onclick={() => asking = true}>Ask for money</Button>{/if}
            {/snippet}
            {#each (department.requests ?? []).slice(0, 4) as row (row.id)}
                <div class="row flex-wrap">
                    <div class="min-w-0 flex-1 basis-28 wrap-anywhere">
                        <p class="text-sm font-semibold">{row.reason}</p>
                        <p class="sub"><span>{row.byName}</span><span>{dateTime(row.at)}</span></p>
                    </div>
                    <Badge status={status[row.state]} />
                    <span class="ml-auto min-w-[9ch] text-right text-sm font-semibold tabular-nums">{money(row.amount)}</span>
                </div>
            {:else}
                <p class="text-sm text-dim">No requests from this department yet.</p>
            {/each}
        </Card>
    </div>
    {#if asking && home.rights.ask}<Transfer {home} {refresh} onclose={() => asking = false} />{/if}
{/if}
