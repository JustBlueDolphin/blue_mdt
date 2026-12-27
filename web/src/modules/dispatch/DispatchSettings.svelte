<script>
    import { onMount } from 'svelte'
    import { Button } from '$kit'
    import Card from '$lib/components/Card.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { call, errorText } from '$lib/api.js'
    import { session } from '$lib/session.svelte.js'
    let department = $state(null), manageable = $state([])
    let alertMinutes = $state(30)
    let zones = $state([]), producers = $state(''), idleMinutes = $state(60), busy = $state(false), error = $state(''), loaded = $state(false), message = $state('')
    let generation = 0
    async function load() {
        const stamp = ++generation
        busy = true; loaded = false; error = ''; message = ''
        try {
            const data = await call('dispatch.settings', { department })
            if (stamp !== generation) return
            zones = data.zones; producers = Object.keys(data.producers).join(', '); idleMinutes = data.idleMinutes; alertMinutes = data.alertMinutes ?? 30; loaded = true
        } catch (err) { if (stamp === generation) error = errorText(err) }
        finally { if (stamp === generation) busy = false }
    }
    async function save() {
        busy = true; error = ''; message = ''
        try {
            await call('dispatch.settingsSave', { department, idleMinutes: Number(idleMinutes), alertMinutes: Number(alertMinutes), zones: zones.map(z => ({ name: z.name, radius: Number(z.radius), coords: { x: Number(z.coords.x), y: Number(z.coords.y), z: Number(z.coords.z) } })), producers: Object.fromEntries(producers.split(',').map(s => s.trim()).filter(Boolean).map(s => [s, true])) })
            message = 'Dispatch settings saved.'
        } catch (err) { error = errorText(err) } finally { busy = false }
    }
    onMount(async () => {
        try { manageable = await call('dispatch.manageDepartments'); department = manageable[0]; if (department) await load() }
        catch (err) { error = errorText(err) }
    })
</script>

{#if error}
    <div class="flex items-center gap-3">
        <p class="text-sm text-danger" role="alert">{error}</p>
        <Button variant="subtle" onclick={load}>Try again</Button>
    </div>
{/if}
<div class="cols">
    <div>
        <Card title="Dispatch settings">
            {#snippet actions()}
                {#if loaded}<Button size="sm" disabled={busy} onclick={save}>Save settings</Button>{/if}
            {/snippet}
            <Select label="Department" bind:value={department} options={session.departments.filter(d => manageable.includes(d.id)).map(d => ({ value: d.id, label: d.name || d.short }))} onchange={load} />
            {#if message}<p class="text-sm text-success" role="status">{message}</p>{/if}
            {#if busy}<p class="text-sm text-dim" role="status">{loaded ? 'Saving…' : 'Loading…'}</p>{/if}
            {#if !busy && !error && manageable.length === 0}<p class="text-sm text-dim">You cannot manage dispatch for any department.</p>{/if}
            {#if loaded}
                <TextField label="Trusted producer resources" hint="Separate names with commas." bind:value={producers} />
                <TextField label="Minutes before an idle call becomes stale" hint="5 to 1,440 minutes" type="number" bind:value={idleMinutes} />
                <TextField label="Minutes before a pending alert expires" hint="1 to 1,440 minutes" type="number" bind:value={alertMinutes} />
            {/if}
        </Card>
    </div>
    {#if loaded}
        <div class="wide">
            <Card title="Patrol zones" count={zones.length}>
                {#snippet actions()}
                    <Button size="sm" variant="subtle" disabled={busy || zones.length >= 32} onclick={() => zones = [...zones, { name: '', coords: { x: 0, y: 0, z: 0 }, radius: 600 }]}>Add zone</Button>
                {/snippet}
                {#each zones as zone, i}
                    <fieldset class="part min-w-0">
                        <div class="mb-2 flex items-center justify-between">
                            <h3 class="text-sm font-semibold">Patrol zone {i + 1}</h3>
                            <Button size="sm" variant="danger" disabled={busy} onclick={() => zones = zones.filter((_, index) => index !== i)}>Remove zone</Button>
                        </div>
                        <div class="grid grid-cols-2 gap-3">
                            <TextField label="Zone {i + 1} name" bind:value={zone.name} maxlength={64} />
                            <TextField label="Zone {i + 1} radius (metres)" type="number" bind:value={zone.radius} />
                        </div>
                        <div class="mt-3 grid grid-cols-3 gap-3">
                            {#each ['x', 'y', 'z'] as axis}
                                <TextField label="Zone {i + 1} {axis.toUpperCase()}" type="number" bind:value={zone.coords[axis]} />
                            {/each}
                        </div>
                    </fieldset>
                {:else}
                    <p class="text-sm text-dim">No patrol zones yet. Add a zone to set its centre and radius.</p>
                {/each}
            </Card>
        </div>
    {/if}
</div>
