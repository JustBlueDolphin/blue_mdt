<script>
    // Charges per suspect. New charges come from the penal code (module legislation) and are stored as a copy,
    // so a later change in law never rewrites the report. Without the penal code, existing charges stay.
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import { money } from '$lib/format.js'
    import Icon from '$lib/components/Icon.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import Booking from './Booking.svelte'
    import { CHARGE_CLASS, recordError } from './common.js'

    let { id, listVersion, suspects, charges, bookings, canEdit = false, penalCode = true, onsaved, saving = $bindable(false) } = $props()

    const storageKey = () => 'mdt:charges:' + session.me?.citizenid
    function savedIds() {
        try {
            const ids = JSON.parse(localStorage.getItem(storageKey()) ?? '[]')
            return Array.isArray(ids) ? ids.filter((id) => typeof id === 'string').slice(0, 12) : []
        } catch { return [] }
    }
    let favourites = $state(savedIds())
    function favourite(id) {
        favourites = favourites.includes(id) ? favourites.filter((key) => key !== id) : [id, ...favourites].slice(0, 12)
        try { localStorage.setItem(storageKey(), JSON.stringify(favourites)) } catch { /* Session only */ }
        if (!query.trim()) search()
    }
    let adding = $state(null)
    let query = $state('')
    let results = $state([])
    let searchError = $state(null)
    let timer
    let request = 0

    const of = (cid) => charges.filter((c) => c.citizenid === cid)
    const totals = (list) => list.reduce((t, c) => ({ fine: t.fine + c.fine * c.count, jail: t.jail + c.jail * c.count, points: t.points + c.points * c.count }), { fine: 0, jail: 0, points: 0 })

    function search() {
        clearTimeout(timer)
        const mine = ++request
        if (!query.trim() && !favourites.length) {
            results = []
            return
        }
        timer = setTimeout(async () => {
            try {
                const found = await call('records.charges.search', query.trim() ? { query: query.trim() } : { favourites })
                if (mine !== request) return
                results = found ?? []
                searchError = null
            } catch (err) {
                if (mine !== request) return
                results = []
                searchError = recordError(err) ?? errorText(err)
            }
        }, 200)
    }

    async function save(list) {
        saving = true
        try {
            await call('records.reports.charges', { id, listVersion, charges: list })
            return true
        } catch (err) {
            toast(recordError(err) ?? errorText(err), 'error')
        } finally {
            await onsaved?.()
            saving = false
        }
    }

    // The stored charges to keep (by row id), optionally without one or with one count changed.
    const kept = (skip = null, change = null) =>
        charges.filter((c) => c.id !== skip).map((c) => ({ id: c.id, count: c.id === change?.id ? change.count : c.count }))

    async function add(cid, charge) {
        if (saving || !await save([...kept(), { citizenid: cid, chargeId: charge.id, count: 1 }])) return
        adding = null
        query = ''
        results = []
    }

    function startAdding(cid) {
        adding = cid
        query = ''
        results = []
        searchError = null
        favourites = savedIds()
        search()
    }
</script>

{#snippet mark(value)}
    <span class="h-4 w-1 flex-none rounded-full" style="background: var(--tone-{CHARGE_CLASS[value]?.tone ?? 'grey'})" title={CHARGE_CLASS[value]?.label}></span>
{/snippet}

<div class="flex flex-col gap-2" class:opacity-60={saving}>
    {#if !penalCode}<p class="text-[13px] text-dim">The penal code is not available, so no new charges can be added.</p>{/if}
    {#each suspects as cid (cid)}
        {@const list = of(cid)}
        {@const sum = totals(list)}
        <div class="part flex flex-col gap-2">
            <div class="flex flex-wrap items-center justify-between gap-2">
                <RefChip type="person" id={cid} />
                <span class="text-[13px] font-semibold text-muted">Penal code · {money(sum.fine)}, {sum.jail} months, {sum.points} licence points</span>
            </div>
            {#each list as charge (charge.id)}
                <div class="flex min-h-7 items-center gap-2 text-sm">
                    {@render mark(charge.class)}
                    <span class="w-14 flex-none font-semibold text-muted">{charge.code}</span>
                    <span class="min-w-0 flex-1 truncate" title={charge.title}>{charge.title}</span>
                    {#if canEdit}
                        <button class="step" aria-label="One fewer" disabled={charge.count <= 1 || saving} onclick={() => save(kept(null, { id: charge.id, count: charge.count - 1 }))}>−</button>
                        <span class="w-6 text-center font-semibold">{charge.count}</span>
                        <button class="step" aria-label="One more" disabled={charge.count >= 99 || saving} onclick={() => save(kept(null, { id: charge.id, count: charge.count + 1 }))}>+</button>
                        <button class="step hover:text-danger" aria-label="Remove charge" disabled={saving} onclick={() => save(kept(charge.id))}><Icon name="x" size={13} /></button>
                    {:else}
                        <span class="text-muted">×{charge.count}</span>
                    {/if}
                </div>
            {:else}
                <p class="text-[13px] text-dim">No charges yet.</p>
            {/each}
            {#if canEdit && penalCode}
                {#if adding === cid}
                    <div data-no-draft class="relative">
                        <!-- svelte-ignore a11y_autofocus -->
                        <input class="h-9 w-full px-3 text-sm" placeholder="Code or name of the charge" bind:value={query} oninput={search} autofocus onkeydown={(e) => { if (e.key === 'Escape') { e.preventDefault(); adding = null } }} />
                        {#if searchError}<p class="mt-1 text-xs text-danger">{searchError}</p>{/if}
                        {#if results.length}
                            <div class="absolute top-full left-0 z-30 mt-1 flex max-h-72 w-full flex-col overflow-y-auto bg-window p-1.5">
                                {#each results as result (result.id)}
                                    <div class="flex items-center">
                                    <button class="px-2 text-lg text-muted hover:text-text" aria-label={`Favourite ${result.code}`} aria-pressed={favourites.includes(result.id)} onclick={() => favourite(result.id)}>{favourites.includes(result.id) ? '★' : '☆'}</button>
                                    <button class="flex min-w-0 flex-1 items-center gap-2 rounded-md px-2 py-2 text-left hover:bg-card-hover" onclick={() => add(cid, result)}>
                                        {@render mark(result.class)}
                                        <span class="text-sm font-semibold">{result.code}</span>
                                        <span class="min-w-0 flex-1 truncate text-sm">{result.title}</span>
                                        <span class="text-[13px] text-muted">{money(result.fine)}, {result.jail_months} mo</span>
                                    </button>
                                    </div>
                                {/each}
                            </div>
                        {/if}
                    </div>
                {:else}
                    <Button size="sm" variant="subtle" onclick={() => startAdding(cid)}><Icon name="plus" size={13} /> Add charge</Button>
                {/if}
            {/if}
            {#if bookings && (list.length || bookings[cid])}
                <Booking report={id} {cid} charges={list} {onsaved} existing={bookings[cid]} />
            {/if}
        </div>
    {:else}
        <p class="text-sm text-dim">Add a suspect to charge them.</p>
    {/each}
</div>
