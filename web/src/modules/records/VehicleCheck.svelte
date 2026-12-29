<script>
    import { call, onPush } from '$lib/api.js'
    import { can, session } from '$lib/session.svelte.js'
    import { dateTime } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import RefChip from '$lib/components/RefChip.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Icon from '$lib/components/Icon.svelte'

    let { plate, model, vehicleId = null, withheld = false } = $props()
    let car = $state(null), warrants = $state([]), unavailable = $state(false)
    let revision = $state(0), checkedAt = $state(0)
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
        if (!can('vehicle.view') || withheld || !vehicleId) return
        call('vehicles.vehicle.get', { id: vehicleId, summary: true }).then(async (result) => {
            if (!current) return
            if (result.id !== vehicleId) { unavailable = true; return }
            checkedAt = Math.floor(Date.now() / 1000)
            car = result
            if (!result.data.owner || !can('warrants.view') || !can('people.view')) return
            const active = await call('people.records', { kind: 'warrant', person: result.data.owner, status: 'open' })
            if (current) warrants = active.rows
        }).catch(() => { if (current) unavailable = true })
        return () => { current = false }
    })
</script>

<button class="row" disabled={!can('vehicle.view') || withheld || car?.status === 'scratched'} onclick={() => open('vehicle', vehicleId ? { id: vehicleId } : { plate })}>
    <Icon name="car" size={16} class="text-dim" />
    <span class="min-w-0 flex-1 truncate text-sm font-semibold">{model || 'Vehicle'}</span>
    <span class="text-[13px] text-muted">{plate}</span>
</button>
{#if withheld}
    <p class="text-sm text-dim">The original registration is unavailable.</p>
{:else if !vehicleId}
    <p class="text-sm text-dim">Plate recorded without a verified vehicle. Select it to check today's registration separately.</p>
{:else if car?.status === 'scratched'}
    <p class="text-sm text-danger">Scratched VIN. Identity withheld.</p>
{:else if car}
    <p class="text-[13px] text-muted">Registration checked {dateTime(checkedAt)}{car.data.plate && car.data.plate !== plate ? ' · Current plate ' + car.data.plate : ''}</p>
    {#if car.data.stolen}<Badge status={{ tone: 'red', label: 'Reported stolen' }} />{/if}
    <div class="flex flex-wrap items-center gap-2 text-sm">
        <span class="text-muted">Current owner</span>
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
