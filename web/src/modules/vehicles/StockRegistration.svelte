<!-- Made with AI. The registration stays read only. BOLOs are separate MDT records. -->
<script>
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { can, session } from '$lib/session.svelte.js'
    import { open } from '$lib/router.svelte.js'
    import { throttledReload } from '$lib/reload.js'
    import RefChip from '$lib/components/RefChip.svelte'
    import NewBolo from './NewBolo.svelte'
    import { lookupMessage } from './lookup.js'

    let { registration } = $props()
    let creating = $state(false), error = $state('')
    let request = 0
    async function refresh() {
        const id = registration.id, generation = session.generation, token = ++request
        try {
            const current = await call('vehicles.vehicle.get', { id, plate: registration.plate })
            if (token !== request || registration.id !== id || generation !== session.generation) return
            registration = current
            error = ''
        } catch (err) {
            if (token !== request || registration.id !== id || generation !== session.generation) return
            error = lookupMessage(err.code) ?? errorText(err)
            creating = false
        }
    }
    const reload = throttledReload(refresh, 400)
    $effect(() => {
        const off = onPush('vehicles.changed', event => { if (event.type === 'bolo') reload() })
        return () => { off(); reload.cancel(); request++ }
    })
</script>

{#if error}
    <p role="alert" class="text-sm text-danger">{error} <button class="underline" onclick={refresh}>Retry lookup</button></p>
{:else}
<section class="card pb-4" aria-label="Qbox registration">
    <header class="flex flex-wrap items-center gap-3 px-4 py-2">
        <h2 class="font-semibold">{registration.plate}</h2>
        <span class="text-sm">{registration.model}</span>
        <span class="ml-auto label">Read only</span>
        {#if can('bolo.create')}<Button onclick={() => creating = true}>New BOLO</Button>{/if}
    </header>
    {#if registration.bolos?.length}
        <div class="notice flex flex-wrap gap-x-6 gap-y-1" style="--tone: var(--tone-red)">
            {#each registration.bolos as alert (alert.id)}
                <button class="text-left hover:underline" onclick={() => open('bolo', { id: alert.id })}>BOLO • {alert.title}</button>
            {/each}
        </div>
    {/if}
    <div class="mt-3 px-4 flex flex-wrap items-center gap-2 text-sm">
        <span class="text-muted">Registered owner</span>
        {#if registration.owner}<RefChip type="person" id={registration.owner} />{:else}No owner listed{/if}
    </div>
    <p class="mt-3 px-4 text-sm text-muted">Qbox registration only. VIN, theft status and vehicle history are unavailable.</p>
</section>
{/if}

{#if creating}
    <NewBolo stock initial={{ type: 'vehicle', id: registration.id, plate: registration.plate, model: registration.model }}
        onclose={() => (creating = false)} oncreated={reload} />
{/if}
