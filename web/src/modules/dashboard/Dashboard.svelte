<script>
    import { throttledReload } from '$lib/reload.js'
    import { call, errorText, onPush } from '$lib/api.js'
    import { website } from '$lib/browser.js'
    import { ago } from '$lib/format.js'
    import Work from './Work.svelte'
    import { open, router } from '$lib/router.svelte.js'
    import { getPage } from '$lib/registry.js'
    import { session } from '$lib/session.svelte.js'
    import { trafficStop } from '../records/common.js'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import VirtualList from '$lib/components/VirtualList.svelte'
    import Avatar from '$lib/components/Avatar.svelte'
    import StatusPicker from '$lib/components/StatusPicker.svelte'
    import StatusPill from '$lib/components/StatusPill.svelte'
    import { Button } from '$kit'

    let { tab } = $props()
    let data = $state(null)
    let request = 0
    let error = $state(null)
    const training = $derived(getPage('pd') ?? getPage('staff'))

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
    const PAGES = { 'reports.week': 'reports', 'units.active': 'roster', 'warrants.open': 'people-warrants', 'bolos.open': 'bolos' }

    function delta(stat) {
        if (typeof stat.value !== 'number' || typeof stat.previous !== 'number') return ''
        const diff = stat.value - stat.previous
        return `${diff > 0 ? '+' : ''}${diff} compared to last week`
    }
</script>

<div class="page">
    <header class="card head">
        <div class="flex flex-1 flex-wrap items-center gap-3">
            <h1>Dashboard</h1>
            {#if getPage('roster')}
                <Button variant="subtle" size="sm" onclick={() => open('roster')}><Icon name="users" size={15} />DPS roster</Button>
            {/if}
            {#if training}
                <Button variant="subtle" size="sm" onclick={() => open(training.id)}><Icon name={training.icon} size={15} />{training.title}</Button>
            {/if}
        </div>
        {#if !website}
            <span class="label">My status</span>
            <div class="min-w-0 max-w-full basis-[550px]"><StatusPicker /></div>
        {/if}
        {#if getPage('report-new')}
            {#if !website && session.me?.departments?.some(d => d.primary && d.type === 'police')}
                <Button variant="subtle" onclick={trafficStop}><Icon name="car" size={16} /> Traffic stop</Button>
            {/if}
            <Button onclick={() => open('report-new')}><Icon name="plus" size={16} /> New report</Button>
        {/if}
    </header>

    {#if error}<p class="text-sm text-danger">{error}</p>{/if}

    <div class="stats grid shrink-0 grid-cols-4 gap-3" style:--figures={data?.stats?.length || 4}>
        {#each data?.stats ?? [] as stat (stat.key)}
            {@const page = PAGES[stat.key]}
            <button class="figure card" disabled={!getPage(page)} onclick={() => open(page)}>
                <span class="value" class:text-dim={stat.unavailable}>{stat.unavailable ? '-' : (stat.value ?? 0)}</span>
                <span class="min-w-0">
                    <span class="block truncate text-[15px] font-semibold text-text">{stat.label}</span>
                    <span class="block truncate text-[13px] text-dim">{stat.unavailable ? 'Not installed' : (stat.hint ?? delta(stat))}</span>
                </span>
            </button>
        {:else}
            {#if !error}{#each [1, 2, 3, 4] as i (i)}<div class="card h-[68px] animate-pulse"></div>{/each}{/if}
        {/each}
    </div>

    <div class="cols">
        <Work {tab} />
        <div>
            <Card title="Units on duty" count={data?.units?.length ?? null} class="fill">
                {#if data?.units?.length}
                    <VirtualList items={data.units}>
                        {#snippet children(unit)}
                            <button class="row" onclick={() => open('officer', { citizenid: unit.citizenid })}>
                                <Avatar src={unit.photo} name={unit.name} size={36} />
                                <span class="min-w-0 flex-1">
                                    <span class="flex items-baseline gap-2 text-[15px] font-semibold">
                                        {#if unit.callsign}<span class="callsign truncate">{unit.callsign}</span>{/if}
                                        <span class="truncate">{unit.name}</span>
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
                {:else}<p class="text-sm text-dim">{data ? 'Nobody is on duty.' : error ? 'The list could not be loaded. It tries again by itself.' : 'Loading…'}</p>{/if}
            </Card>
        </div>
    </div>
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

    :global(.narrow) .stats { grid-template-columns: repeat(min(2, var(--figures)), minmax(0, 1fr)); }
    :global(.narrow) .stats .figure:last-child:nth-child(odd) { grid-column: 1 / -1; }
</style>
