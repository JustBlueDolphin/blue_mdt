<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import { recordError } from './common.js'

    let { params } = $props()
    let request = $derived.by(() => {
        session.generation
        return call('records.dispatch.get', { id: params.id })
    })
</script>

<div class="page scroll">
    {#await request}
        <p class="text-sm text-dim">Loading…</p>
    {:then incident}
        <header class="card head">
            <div class="min-w-0 flex-1">
                <h1>{incident.title}</h1>
                <div class="facts"><span>{dateTime(incident.occurred)}</span><span>{incident.location}</span></div>
            </div>
            {#if incident.reportId}
                <Button onclick={() => open('report', { id: incident.reportId })}>Open report</Button>
            {:else if incident.reportRestricted}
                <p class="max-w-xs text-sm text-muted">Ask the owning department for access to this call’s report.</p>
            {:else if can('reports.create')}
                <Button onclick={() => open('report-new', { call: incident.id })}>Start report</Button>
            {/if}
        </header>
        <div class="cols">
            <div>
                <Card title="Units" count={incident.units?.length ?? 0}>
                    <div class="flex flex-wrap gap-2">
                        {#each incident.units ?? [] as unit}<RefChip type="officer" id={unit.id} />{:else}<p class="text-sm text-dim">Nobody attached.</p>{/each}
                    </div>
                </Card>
            </div>
            <div>
                {#if incident.plate && can('vehicle.view')}
                    <Card title="Vehicle">
                        <button class="row" onclick={() => open('vehicle', { plate: incident.plate })}>
                            <Icon name="car" size={16} class="text-dim" />
                            <span class="min-w-0 flex-1 truncate text-sm font-semibold">{incident.model ?? 'Vehicle'}</span>
                            <span class="text-[13px] text-muted">{incident.plate}</span>
                        </button>
                    </Card>
                {/if}
            </div>
        </div>
    {:catch err}
        <p role="alert" class="text-sm text-danger">{recordError(err) ?? errorText(err)}</p>
    {/await}
</div>
