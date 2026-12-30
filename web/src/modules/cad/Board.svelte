<script>
    import { tick } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime, time, quantity } from '$lib/format.js'
    import { getPage } from '$lib/registry.js'
    import { open, router } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { medicalRights } from '../medical/index.js'
    import { ATLAS, atlasTiles, lists, mapped, service, statuses } from './board.js'
    import RegionMap from './Map.svelte'

    let { tab, narrow } = $props()
    let board = $state.raw(null), error = $state(''), retry = $state(0)
    let tiles = $state.raw(atlasTiles(window.location.origin))
    let width = $state(0), pane = $state('calls'), selected = $state(null), query = $state('')
    const compact = $derived(narrow || width < 910)
    const data = $derived(lists(board))
    const needle = $derived(query.trim().toLowerCase())
    const calls = $derived(data.calls.filter(row => matches(row, row.crew, 'P' + row.priority)))
    const units = $derived(data.units.filter(unit => matches(unit, unit.calls, statuses[unit.status]?.label)))
    const records = $derived(session.me?.dispatch?.reports && getPage('dispatch-call'))
    const clinical = $derived(session.me?.dispatch?.medical && ['ems', 'hospital'].includes(board?.me.service)
        && medicalRights().clinical && getPage('medical'))

    function matches(row, links, extra) {
        if (!needle) return true
        return [row.label, service[row.service], extra, ...links.map(item => item.label)]
            .some(text => text?.toLowerCase().includes(needle))
    }

    // Tabs stay mounted while hidden. Never poll in the background, overlap
    // requests or show a previous character's reply after a session change.
    $effect(() => {
        session.identity
        session.policyGeneration
        retry
        board = null
        error = ''
        if (!session.open || tab.key !== router.active || !getPage('cad')) return
        let cancelled = false, timer, timeout
        async function refresh() {
            timeout = setTimeout(() => {
                board = null
                error = 'Dispatch has not responded. Check your connection or retry.'
            }, 10000)
            try {
                const next = await call('cad.board')
                if (cancelled) return
                board = next
                error = ''
            } catch (err) {
                if (cancelled) return
                board = null
                error = err.code === 'dispatch_unavailable' ? 'Live dispatch is unavailable. Retrying automatically.' : errorText(err)
                if (['no_access', 'no_permission', 'off_duty', 'session_changed'].includes(err.code)) return
            } finally { clearTimeout(timeout) }
            timer = setTimeout(refresh, 3000)
        }
        refresh()
        return () => { cancelled = true; clearTimeout(timer); clearTimeout(timeout) }
    })

    async function choose(item) {
        pane = item.key.startsWith('call-') ? 'calls' : 'units'
        if (![...calls, ...units].some(row => row.key === item.key)) query = ''
        selected = item.key
        await tick()
        const button = document.getElementById('cad-' + item.key)
        button?.focus({ preventScroll: true })
        button?.parentElement?.scrollIntoView({ block: 'nearest' })
    }

    function toggle(item) {
        if (selected === item.key) selected = null
        else choose(item)
    }
</script>

{#snippet position(row)}
    {#if mapped(row, tiles.length ? ATLAS : undefined)}
        <span>Grid {Math.round(row.x)}, {Math.round(row.y)}</span>
        {#if compact}<Button variant="outline" size="sm" onclick={() => pane = 'map'}>Show on map</Button>{/if}
    {:else}
        <span>Location unavailable</span>
    {/if}
{/snippet}

<div class="page" bind:clientWidth={width}>
    <header class="card head">
        <h1>Live dispatch</h1>
        {#if board}
            <span class="badge" style="--tone:var(--tone-green)" title="Updates every 3 seconds while this tab is open">{service[board.me.service]}</span>
            <label class="search">
                <Icon name="search" size={16} />
                <input type="search" aria-label="Find calls or units" placeholder="Find calls or units" bind:value={query} />
            </label>
        {/if}
    </header>
    {#if error}
        <div class="flex flex-wrap items-center gap-3">
            <p role="alert" class="text-sm text-danger">{error}</p>
            <Button variant="outline" onclick={() => retry++}>Retry</Button>
        </div>
    {:else if !board}
        <p role="status" class="text-sm text-dim">Connecting to dispatch…</p>
    {:else}
        {#if compact}
            <div role="group" aria-label="Dispatch view" class="switch">
                {#each [['calls', 'Calls', calls.length], ['map', 'Map'], ['units', 'Units', units.length]] as part}
                    <button class="chip" class:on={pane === part[0]} aria-pressed={pane === part[0]}
                        onclick={() => pane = part[0]}>{part[1]} {part[2] ?? ''}</button>
                {/each}
            </div>
        {/if}
        <div class="workspace" class:compact>
            {#if !compact || pane === 'calls'}
                <section class="card list" aria-label="Active calls">
                    <header><h2>Active calls</h2><span class="count">{calls.length}</span></header>
                    <div class="rows">
                        {#each calls as row (row.key)}
                            {@const expanded = selected === row.key}
                            <div class="entry" class:expanded>
                                <button class="summary" id={'cad-' + row.key} aria-expanded={expanded} onclick={() => toggle(row)}>
                                    <span class="line">
                                        <strong class:priority={row.priority === 2} class:urgent={row.priority === 1}>P{row.priority}</strong>
                                        <strong>{row.code}</strong>
                                        <span>#{row.id}</span>
                                        <span class="ml-auto" title={dateTime(row.created)}>{time(row.created)}</span>
                                    </span>
                                    <strong class="title">{row.title}</strong>
                                    <span class="line">
                                        <span>{service[row.service]}{row.shared ? ' · Shared' : ''}</span>
                                        <span class="ml-auto">{quantity(row.crew.length, 'unit')}</span>
                                    </span>
                                </button>
                                {#if expanded}
                                    <div class="details">
                                        <div class="line">{@render position(row)}</div>
                                        {#each row.crew as unit (unit.key)}
                                            <button class="link" onclick={() => choose(unit)}>
                                                <Icon name="user" size={15} class="shrink-0" />{unit.label}
                                            </button>
                                        {/each}
                                        {#if records || clinical}
                                            <div class="line">
                                                {#if records}<Button size="sm" variant="outline" onclick={() => open('dispatch-call', { id: row.id })}>Call details</Button>{/if}
                                                {#if clinical}<Button size="sm" variant="outline" onclick={() => open('medical', { call: row.id })}>Medical</Button>{/if}
                                            </div>
                                        {/if}
                                    </div>
                                {/if}
                            </div>
                        {:else}
                            <p class="p-4 text-sm text-dim">{needle ? 'No calls match this search.' : 'No active calls for your service.'}</p>
                        {/each}
                    </div>
                </section>
            {/if}
            {#if !compact || pane === 'map'}
                <RegionMap {calls} {units} {selected} {choose} {tiles} onTileError={() => tiles = []} />
            {/if}
            {#if !compact || pane === 'units'}
                <section class="card list" aria-label="Units on duty">
                    <header><h2>Units on duty</h2><span class="count">{units.length}</span></header>
                    <div class="rows">
                        {#each units as unit (unit.key)}
                            {@const expanded = selected === unit.key}
                            <div class="entry" class:expanded>
                                <button class="summary" id={'cad-' + unit.key} aria-expanded={expanded} onclick={() => toggle(unit)}>
                                    <strong class="title">{unit.label}{unit.citizenid === board.me.citizenid ? ' (you)' : ''}</strong>
                                    <span class="line">
                                        <span>{service[unit.service]}</span>
                                        <Badge status={statuses[unit.status]} />
                                    </span>
                                    {#if unit.calls.length}
                                        <span class="line">{unit.calls.length === 1 ? 'Call' : 'Calls'} {unit.calls.map(item => '#' + item.id).join(', ')}</span>
                                    {/if}
                                </button>
                                {#if expanded}
                                    <div class="details">
                                        <div class="line">{@render position(unit)}</div>
                                        {#each unit.calls as item (item.key)}
                                            <button class="link" onclick={() => choose(item)}>
                                                <Icon name="radio" size={15} class="shrink-0" />{item.label}
                                            </button>
                                        {:else}
                                            <span class="text-muted">No visible assignments</span>
                                        {/each}
                                    </div>
                                {/if}
                            </div>
                        {:else}
                            <p class="p-4 text-sm text-dim">{needle ? 'No units match this search.' : 'No units to show.'}</p>
                        {/each}
                    </div>
                </section>
            {/if}
        </div>
    {/if}
</div>

<style>
    .search {
        display: flex; align-items: center; gap: 8px; padding: 0 10px; height: 36px;
        width: min(100%, 280px); margin-left: auto; background: var(--well);
        color: var(--text-dim); border-radius: var(--radius-sm); box-shadow: var(--field-rest);
    }
    .search:focus-within { box-shadow: var(--field-focus) }
    .search input { width: 100%; min-width: 0; font-size: 14px; color: var(--text); box-shadow: none; outline: none }
    .workspace { flex: 1; min-height: 0; display: grid; grid-template-columns: 1fr 1.1fr 1fr; grid-template-rows: minmax(0,1fr); gap: var(--column-gap, 12px) }
    .workspace.compact { grid-template-columns: minmax(0, 1fr) }
    .switch { display: flex; gap: 4px }
    .switch button { flex: 1; justify-content: center }
    .list { min-height: 0; overflow: hidden }
    .list header { display: flex; align-items: center; gap: 8px; padding: 4px 14px; font-size: 14px }
    .rows { overflow: auto; min-height: 0; overscroll-behavior: contain }
    .entry + .entry { border-top: 1px solid var(--line) }
    .entry { overflow-wrap: anywhere; font-size: 14px }
    .entry.expanded { background: var(--chosen); box-shadow: inset 3px 0 var(--accent-mark) }
    .summary, .details { display: flex; flex-direction: column; gap: 5px; width: 100%; text-align: left; padding: 12px 14px }
    .summary:hover { background: var(--card-hover) }
    .details { padding-top: 0 }
    .line, .link { display: flex; align-items: center; flex-wrap: wrap; gap: 4px 10px; color: var(--text-muted); font-size: 13px }
    .link { flex-wrap: nowrap; text-align: left; font-size: 14px; font-weight: 600; color: var(--accent-light); min-height: 30px }
    .link:hover { text-decoration: underline }
    .title { font-size: 15px; font-weight: 600 }
    .priority { color: var(--tone-amber) }
    .urgent { color: var(--tone-red) }
    @container page-space (max-width: 580px) { .search { width: 100% } }
</style>
