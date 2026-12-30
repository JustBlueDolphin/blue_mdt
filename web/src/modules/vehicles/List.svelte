<script>
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, onPush } from '$lib/api.js'
    import { can, session } from '$lib/session.svelte.js'
    import { consumeIntent, open } from '$lib/router.svelte.js'
    import { toastError, toast } from '$lib/ui.svelte.js'
    import { ago } from '$lib/format.js'
    import Badge from '$lib/components/Badge.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import NewBolo from './NewBolo.svelte'
    import StockRegistration from './StockRegistration.svelte'
    import { lookupMessage } from './lookup.js'
    import { seconds, vehicleDateTime } from './dates.js'
    import { status } from './status.js'

    let { tab } = $props()
    const kind = $derived(tab.page.slice(0, -1))
    const titles = { vehicle: 'Vehicles', bolo: 'BOLOs', impound: 'Impounds', weapon: 'Weapons' }
    const hints = { vehicle: 'Plate or VIN', weapon: 'Weapon or serial', bolo: 'Title or subject', impound: 'Title or vehicle' }
    let query = $state(''), busy = $state(false), table = $state(), onlyOpen = $state(false)
    let dialog = $state(null), serial = $state(''), reason = $state(''), located = $state(null)
    let preview = $state(null), stock = $state(false), unavailable = $state(null)
    let loadNumber = 0
    let linkVersion = $state(0)
    let nextLink = 0
    $effect.pre(() => {
        if (kind === 'bolo' && consumeIntent(tab?.key)?.open) {
            query = ''
            onlyOpen = true
            linkVersion = ++nextLink
        }
    })
    const columns = [
        { key: 'title', label: 'Record' },
        { key: 'status', label: 'Status', width: '160px' },
        { key: 'updated', label: 'Changed', width: '140px' },
    ]
    $effect(() => onPush('vehicles.changed', (event) => { if (event.type === kind) table?.reload() }))
    $effect(() => { query; kind; session.generation; preview = null })

    async function list(page) {
        const current = ++loadNumber
        try {
            const result = await call('vehicles.' + kind + '.list', { ...page, query, open: onlyOpen })
            if (current === loadNumber) { stock = result.stock === true; unavailable = null }
            return result
        } catch (err) {
            if (kind !== 'vehicle' || !['integration_unavailable', 'integration_failed'].includes(err.code)) throw err
            if (current === loadNumber) { unavailable = lookupMessage(err.code); stock = false; preview = null }
            return { rows: [], total: 0 }
        }
    }

    function show(mode) {
        serial = query.trim()
        reason = ''
        located = null
        dialog = mode
    }

    async function lookup() {
        const input = (kind === 'vehicle' ? query : serial).trim()
        if (!input || busy) return
        const generation = session.generation
        preview = null
        busy = true
        try {
            if (dialog === 'locate') {
                if (!reason.trim()) return
                located = await call('vehicles.weapon.locate', { serial: input, reason })
                return
            }
            const result = kind === 'vehicle' ? await call('vehicles.lookup', { query: input })
                : await call('vehicles.weapon.observe', { serial: input })
            if (generation !== session.generation || (kind === 'vehicle' && input !== query.trim())) return
            if (result.stock) { ++loadNumber; preview = result; stock = true; unavailable = null; return }
            if (result.scratched) return toast('VIN is scratched. Identity is withheld.', 'error')
            dialog = null
            table?.reload()
            open(kind, { id: result.id })
        } catch (err) {
            toastError(kind === 'vehicle' ? lookupMessage(err.code) ?? err : err)
        }
        finally { busy = false }
    }
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">{titles[kind]}</h1>
        {#if kind === 'bolo'}
            <label class="label flex items-center gap-2">Open only <Toggle checked={onlyOpen} onchange={(v) => onlyOpen = v} /></label>
        {/if}
        <SearchInput bind:value={query} class="w-72" placeholder={stock && kind === 'vehicle' ? 'Exact plate' : hints[kind]} onsearch={() => table?.reload(1)} />
        {#if kind === 'vehicle' && can('vehicle.create')}
            <Button disabled={busy || !query.trim()} onclick={lookup}>Look up vehicle</Button>
        {:else if kind === 'weapon'}
            {#if can('weapons.locate')}<Button variant="subtle" onclick={() => show('locate')}>Locate a weapon</Button>{/if}
            {#if can('weapon.create')}<Button onclick={() => show('observe')}>Record weapon I hold</Button>{/if}
        {:else if kind === 'bolo' && can('bolo.create')}
            <Button onclick={() => show('bolo')}><Icon name="plus" size={16} /> New BOLO</Button>
        {/if}
        {#if kind === 'impound'}
            <p class="w-full text-sm text-muted">Use /mdtimpound beside an empty vehicle in a lot drop-off zone. The VIN is registered automatically when permitted. The owner pays the lot and storage fees. A police hold stops collection. Staff release waives the fees.</p>
        {/if}
    </header>
    {#if preview && stock}
        <StockRegistration registration={preview} />
    {:else}
        <DataTable bind:this={table} {columns} key={kind + ':' + onlyOpen + ':' + linkVersion} load={list}
            onrowclick={(row) => open(kind, { id: row.id })}
            empty={unavailable ?? (stock && kind === 'vehicle' ? 'Enter an exact plate and choose Look up vehicle to check its Qbox registration.' : 'No matching records.')}>
            {#snippet cell(row, column)}
                {#if column.key === 'title'}
                    <p class="text-[15px] font-semibold">{row.title}</p>
                    {#if kind === 'impound' || kind === 'bolo'}
                        <p class="sub">
                            {#if row.data.subjectType}<span>{row.data.subjectType === 'person' ? 'Person' : 'Vehicle'}</span>{/if}
                            <span>{row.registration?.plate ?? row.subject}</span>
                            {#if row.registration?.model}<span>{row.registration.model}</span>{/if}
                            {#if row.data.reason}<span>{row.data.reason}</span>{/if}
                        </p>
                    {/if}
                {:else if column.key === 'status'}
                    <Badge status={status(row.status)} />
                {:else if row.updated_at}
                    <span class="text-sm text-muted" title={vehicleDateTime(row.updated_at)}>{ago(seconds(row.updated_at))}</span>
                {:else}<span class="text-sm text-muted">Unknown</span>{/if}
            {/snippet}
        </DataTable>
    {/if}
</div>

{#if dialog === 'bolo'}
    <NewBolo {stock} onclose={() => (dialog = null)} oncreated={() => table?.reload(1)} />
{:else if dialog}
    <Modal title={dialog === 'locate' ? 'Locate a weapon' : 'Record weapon I hold'} onclose={() => busy || (dialog = null)}>
        <TextField label="Exact weapon serial" maxlength={62} bind:value={serial} disabled={busy || !!located} onenter={lookup} />
        {#if dialog === 'locate'}
            <TextField label="Reason for lookup" hint="This lookup is audited." maxlength={500} bind:value={reason} disabled={busy || !!located} onenter={lookup} />
            {#if located}
                <div class="flex flex-wrap items-center gap-2 text-sm">Observed holder <RefChip type="person" id={located.citizenid} /></div>
                <p class="text-[13px] text-muted">Observed {vehicleDateTime(located.observedAt)}. The holder can change.</p>
            {/if}
        {/if}
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => (dialog = null)}>{located ? 'Done' : 'Cancel'}</Button>
            {#if !located}
                <Button disabled={busy || !serial.trim() || (dialog === 'locate' && !reason.trim())} onclick={lookup}>{dialog === 'locate' ? 'Locate current holder' : 'Record weapon'}</Button>
            {/if}
        {/snippet}
    </Modal>
{/if}
