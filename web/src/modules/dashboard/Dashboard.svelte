<script>
    import { throttledReload } from '$lib/reload.js'
    import { call, errorText, onPush } from '$lib/api.js'
    import { website } from '$lib/browser.js'
    import { ago } from '$lib/format.js'
    import Work from './Work.svelte'
    import { open, router } from '$lib/router.svelte.js'
    import { getPage } from '$lib/registry.js'
    import { department, session } from '$lib/session.svelte.js'
    import { trafficStop } from '../records/common.js'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import VirtualList from '$lib/components/VirtualList.svelte'
    import Avatar from '$lib/components/Avatar.svelte'
    import StatusPill from '$lib/components/StatusPill.svelte'
    import { Button } from '$kit'

    let { tab } = $props()
    let data = $state(null)
    let request = 0
    let error = $state(null)
    let unitFilter = $state('')
    const agency = $derived(department(session.me?.primary))
    const units = $derived.by(() => {
        if (!Array.isArray(data?.units)) return []
        if (!unitFilter) return data.units
        return data.units.filter(unit => unitFilter === 'responding'
            ? unit.status === 'onscene' || unit.status === 'enroute'
            : unit.status === unitFilter)
    })

    async function load() {
        const id = ++request
        try {
            const result = await call('dashboard.overview')
            if (id !== request) return
            data = result
            error = null
        } catch (err) {
            if (id === request) { data = null; error = errorText(err) }
        }
    }

    $effect(() => {
        session.generation
        data = null
        error = null
        if (router.active !== tab.key) return
        load()
        const timer = setInterval(load, 30000)
        const reload = throttledReload(load)
        const stops = ['units.changed', 'records.changed', 'people.changed', 'vehicles.changed'].map(name => onPush(name, reload))
        return () => {
            request++
            clearInterval(timer)
            stops.forEach(stop => stop())
            reload.cancel()
        }
    })

    // Where a figure leads when it is pressed.
    const figures = {
        'reports.week': { page: 'reports', icon: 'file', params: { week: true } },
        'units.active': { page: 'roster', icon: 'users', params: { onDuty: true } },
        'warrants.open': { page: 'people-warrants', icon: 'gavel', params: { open: true } },
        'bolos.open': { page: 'bolos', icon: 'alert', params: { open: true } },
    }

    function delta(stat) {
        if (typeof stat.value !== 'number' || typeof stat.previous !== 'number') return ''
        const diff = stat.value - stat.previous
        return `${diff > 0 ? '+' : ''}${diff} compared to last week`
    }
</script>

<div class="page dashboard-page">
    <header class="card head">
        <div class="dash-heading">
            <h1>Dashboard</h1>
            {#if agency?.name}<div class="facts">{agency.name}</div>{/if}
        </div>
        {#if getPage('report-new')}
            <div class="dash-actions">
                {#if !website && session.me?.departments?.some(d => d.primary && d.type === 'police')}
                    <Button variant="subtle" onclick={trafficStop}><Icon name="car" size={16} /> Traffic stop</Button>
                {/if}
                <Button onclick={() => open('report-new')}><Icon name="plus" size={16} /> New report</Button>
            </div>
        {/if}
    </header>

    {#if error}<p class="text-sm text-danger">{error}</p>{/if}

    <div class="cols dashboard-queues">
        <div class="dashboard-units">
            <Card title="Units on duty" count={data ? units.length : null} class="fill">
                {#snippet actions()}
                    <select class="unit-filter" aria-label="Filter units" bind:value={unitFilter} data-no-draft>
                        <option value="">All units</option>
                        <option value="available">Available</option>
                        <option value="responding">Responding</option>
                        <option value="busy">Busy</option>
                    </select>
                {/snippet}
                {#if units.length}
                    {#key unitFilter}
                        <VirtualList items={units}>
                            {#snippet children(unit)}
                                <button class="row h-full" onclick={() => open('officer', { citizenid: unit.citizenid })}>
                                    <Avatar src={unit.photo} name={unit.name} size={36} />
                                    <span class="min-w-0 flex-1">
                                        <span class="unit-heading flex items-baseline gap-2 text-[15px] font-semibold">
                                            {#if unit.callsign}<span class="callsign max-w-full truncate">{unit.callsign}</span>{/if}
                                            <span class="max-w-full truncate" title={unit.name}>{unit.name}</span>
                                        </span>
                                        <span class="sub mt-0 flex-nowrap overflow-hidden whitespace-nowrap">
                                            <Dept of={{ short: unit.departmentShort ?? '', colour: unit.colour }} />
                                            <span>{unit.rank ?? ''}</span>
                                            {#if unit.statusAt}<span>{ago(unit.statusAt)}</span>{/if}
                                        </span>
                                    </span>
                                    <StatusPill value={unit.status} />
                                </button>
                            {/snippet}
                        </VirtualList>
                    {/key}
                {:else if data?.units?.length}
                    <p class="py-3 text-sm text-dim">No units match this status.</p>
                {:else}<p class="text-sm text-dim">{data ? 'Nobody is on duty.' : error ? 'The list could not be loaded. It tries again by itself.' : 'Loading…'}</p>{/if}
            </Card>
        </div>
        <Work {tab} />
    </div>

    {#if data?.stats?.length || (!data && !error)}
        <div class="stats grid shrink-0" style:--figures={data?.stats?.length || 4}>
            {#each data?.stats ?? [] as stat (stat.key)}
                {@const figure = figures[stat.key]}
                {@const hint = stat.unavailable ? 'Unavailable' : (stat.hint ?? delta(stat))}
                <button class="figure card" data-stat={stat.key} title={hint || undefined} disabled={!getPage(figure?.page)} onclick={() => open(figure.page, figure.params)}>
                    <span class="figure-icon"><Icon name={figure?.icon ?? 'file'} size={21} /></span>
                    <span class="value" class:text-muted={stat.unavailable}>{stat.unavailable ? '–' : (stat.value ?? '–')}</span>
                    <span class="min-w-0">
                        <span class="block truncate text-[15px] font-semibold text-text">{stat.label}</span>
                        {#if hint}<span class="sr-only">{hint}</span>{/if}
                    </span>
                </button>
            {:else}
                {#each [1, 2, 3, 4] as i (i)}<div class="card h-[68px] animate-pulse"></div>{/each}
            {/each}
        </div>
    {/if}
</div>

<style>
    .stats {
        grid-template-columns: repeat(var(--figures), minmax(0, 1fr));
        gap: 1px;
        overflow: hidden;
        border-radius: var(--radius);
        background: var(--line);
    }

    .stats > .card {
        border-radius: 0;
        box-shadow: none;
    }

    .stats > .figure:focus-visible {
        outline-offset: -4px;
    }

    .stats .value {
        font-size: 24px;
        font-weight: 600;
        font-variant-numeric: tabular-nums;
        letter-spacing: normal;
    }

    .callsign {
        font-family: var(--font-mono);
        font-size: 13px;
        font-weight: 500;
        color: var(--tone-blue);
    }

    /* Callsigns stack above names in compact workspaces. Keep all three lines within a virtual row. */
    @container page-space (max-width: 1110px) {
        .unit-heading { line-height: 1.1; }
        .dashboard-units .sub { line-height: 1.2; }
    }

    :global(.narrow) .stats { grid-template-columns: repeat(min(2, var(--figures)), minmax(0, 1fr)); }
    :global(.narrow) .stats .figure:last-child:nth-child(odd) { grid-column: 1 / -1; }
</style>
