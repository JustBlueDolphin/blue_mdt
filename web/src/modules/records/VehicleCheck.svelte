<script>
    import { call, onPush } from '$lib/api.js'
    import { can, session } from '$lib/session.svelte.js'
    import { open } from '$lib/router.svelte.js'
    import RefChip from '$lib/components/RefChip.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Icon from '$lib/components/Icon.svelte'

    let { plate, model } = $props()
    let car = $state(null), warrants = $state([]), unavailable = $state(false)
    let revision = $state(0)
    $effect(() => onPush('vehicles.changed', (e) => {
        if (e.type === 'bolo' || e.type === 'vehicle' && (!car || e.id === car.id)) revision++
    }))
    $effect(() => onPush('people.changed', () => { if (car?.data.owner) revision++ }))
    $effect(() => {
        revision
        session.generation
        let current = true
        car = null
        warrants = []
        unavailable = false
        if (!can('vehicle.view')) return
        call('vehicles.vehicle.get', { plate, summary: true }).then(async (result) => {
            if (!current) return
            car = result
            if (!result.data.owner || !can('warrants.view') || !can('people.view')) return
            const active = await call('people.records', { kind: 'warrant', person: result.data.owner, status: 'open' })
            if (current) warrants = active.rows
        }).catch(() => { if (current) unavailable = true })
        return () => { current = false }
    })
</script>

<!-- Reuse the registration tab when the check identified it. An unregistered plate can still be looked up. -->
<button class="row" disabled={!can('vehicle.view') || car?.status === 'scratched'} onclick={() => open('vehicle', car?.id ? { id: car.id } : { plate })}>
    <Icon name="car" size={16} class="text-dim" />
    <span class="min-w-0 flex-1 truncate text-sm font-semibold">{model || 'Vehicle'}</span>
    <span class="text-[13px] text-muted">{plate}</span>
</button>
{#if car?.status === 'scratched'}
    <p class="text-sm text-danger">Scratched VIN. Identity withheld.</p>
{:else if car}
    {#if car.data.stolen}<Badge status={{ tone: 'red', label: 'Reported stolen' }} />{/if}
    <div class="flex flex-wrap items-center gap-2 text-sm">
        <span class="text-muted">Owner</span>
        {#if car.data.owner}<RefChip type="person" id={car.data.owner} />{:else}{car.data.ownedBy ?? 'Unregistered'}{/if}
    </div>
    {#each car.bolos ?? [] as alert (alert.id)}
        <button class="row text-sm text-danger" onclick={() => open('bolo', { id: alert.id })}>BOLO • {alert.title}</button>
    {/each}
    {#each warrants as warrant (warrant.id)}
        <button class="row text-sm text-danger" onclick={() => open('people-warrant', { id: warrant.id })}>
            {warrant.scope ? 'Search warrant' : 'Owner wanted'} • {warrant.title}
        </button>
    {/each}
{/if}
{#if unavailable}
    <p class="text-[13px] text-dim">{car ? 'Warrant check unavailable.' : 'No registration details available. Open the vehicle to look it up.'}</p>
{/if}
