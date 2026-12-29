<script>
    import { call, errorText, onPush } from '$lib/api.js'
    import { getPage } from '$lib/registry.js'
    import { trainingCall, trainingChannel } from '../pd/scope.js'
    import NoticeSummary from '../bulletins/NoticeSummary.svelte'
    import { openRecord, resolveRef } from '$lib/refs.js'
    import { reference, router, activate, open } from '$lib/router.svelte.js'
    import { recordType, session } from '$lib/session.svelte.js'
    import { confirm } from '$lib/ui.svelte.js'
    import { throttledReload } from '$lib/reload.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'

    let { tab } = $props()
    let groups = $state.raw([])
    let links = $state.raw([])
    let error = $state('')
    let mine = $state(null)
    const training = $derived(getPage('pd') ?? getPage('staff'))
    const reminders = $derived(mine ? [
        { count: mine.expired, label: 'expired', tone: 'red' },
        { count: mine.due, label: 'due within 30 days', tone: 'amber' },
        { count: mine.followup, label: mine.followup === 1 ? 'follow-up' : 'follow-ups', tone: 'blue' },
    ].filter(item => item.count > 0) : [])
    let loaded = $state(false)
    const visible = $derived(router.active === tab.key)
    const route = type => getPage(type === 'icu' ? 'medical' : recordType(type)?.route?.page)
    // Keep the department's queues together, even when no open warrants are visible.
    const openGroup = $derived(groups.find(g => g.type === 'warrant' && g.label === 'Open warrants'))
    const columns = $derived([groups.filter(g => g !== openGroup), openGroup ? [openGroup, ...links] : links])

    // Personal reminders have a separate audience from shared work. Never fetch another officer's notes here.
    $effect(() => {
        const department = session.me?.primary
        session.generation
        mine = null
        if (!visible || !department || !training) return
        let sequence = 0
        async function load() {
            const id = ++sequence
            try {
                const result = await trainingCall('mine', { department })
                if (id === sequence) mine = result
            } catch { if (id === sequence) mine = null }
        }
        load()
        const refresh = throttledReload(load, 500)
        const off = onPush(trainingChannel() + '.changed', refresh)
        const timer = setInterval(load, 60000)
        return () => { sequence++; off(); refresh.cancel(); clearInterval(timer) }
    })

    async function visit(group, item) {
        if (group.type === 'icu') return open('medical', { id: item.id, view: 'icu' })
        if ((group.type ?? item.type) === 'warrant') {
            const generation = session.generation
            const details = item.warrant
            const body = [details?.name, details?.kind && details.kind + ' warrant', item.title].filter(Boolean).join(' · ')
            const agreed = await confirm({ title: 'Do you want to open this warrant?', body, confirm: 'Open warrant' })
            if (!agreed || !visible || generation !== session.generation || !route('warrant')) return
        }
        if (item.go) item.go()
        else openRecord(group.type, item.id)
    }

    $effect(() => {
        const generation = session.generation
        groups = []
        error = ''
        loaded = false
        if (!visible) return
        let request = 0
        async function load() {
            const id = ++request
            try {
                const result = await call('dashboard.work', { since: session.since })
                if (generation !== session.generation || id !== request) return
                groups = Array.isArray(result) ? result.filter(group => group.items?.length && route(group.type)) : []
                error = ''
                loaded = true
            } catch (err) {
                if (id === request) { groups = []; loaded = false; error = errorText(err) }
            }
        }
        load()
        const timer = setInterval(load, 60000)
        const off = onPush('dashboard.refresh', load)
        const refresh = throttledReload(load, 450)
        const stops = ['people.changed', 'courts.changed', 'hearings.changed', 'records.changed', 'vehicles.changed', 'medical.icu.changed',
            'bulletins.changed', 'bulletins.sopsChanged', 'bulletins.sopsAcked', 'legislation.changed'].map(name => onPush(name, refresh))
        return () => { clearInterval(timer); off(); stops.forEach(stop => stop()); refresh.cancel(); request++ }
    })

    $effect(() => {
        const generation = session.generation
        links = []
        if (!visible) return
        const pins = router.tabs.filter(t => t.pinned && getPage(t.page))
        const pinned = new Set(pins.map(reference).filter(Boolean).map(r => r.type + ':' + r.id))
        const recent = router.recent.filter(r => route(r.type) && !pinned.has(r.type + ':' + r.id))
        let cancelled = false
        async function label(ref, key) {
            const info = await resolveRef(ref.type, ref.id)
            if (!info?.title || info.restricted || info.missing) return null
            return { type: ref.type, title: info.title, icon: recordType(ref.type)?.icon, go: () => key ? activate(key) : openRecord(ref.type, ref.id) }
        }
        Promise.all([
            Promise.all(pins.map(t => {
                const ref = reference(t)
                const page = getPage(t.page)
                return ref ? label(ref, t.key) : { title: page.title, icon: page.icon, go: () => activate(t.key) }
            })),
            Promise.all(recent.map(r => label(r))),
        ]).then(([p, r]) => {
            if (cancelled || session.generation !== generation) return
            links = [{ label: 'Pinned', items: p.filter(Boolean) }, { label: 'Recent', items: r.filter(Boolean) }].filter(g => g.items.length)
        })
        return () => { cancelled = true }
    })
</script>

{#each columns as column, side (side)}
    {#if side === 0 || column.length}
    <div class:queue-primary={side === 0} class:queue-other={side === 1} class:wide={side === 0 && !columns[1].length}>
        {#if side === 0 && error}<p class="text-sm text-danger">Your open work could not be loaded. {error}</p>{/if}
        {#if side === 0 && visible && getPage('notices')}<NoticeSummary />{/if}
        {#if side === 0 && reminders.length && training}
            <Card title="My training">
                <button class="row" onclick={() => open(training.id, { citizenid: session.me.citizenid })}>
                    <Icon name="badge" size={18} class="flex-none text-dim" />
                    <span class="flex flex-1 flex-wrap gap-x-3 gap-y-1 text-sm font-semibold">
                        {#each reminders as item (item.label)}
                            <span style:color="var(--tone-{item.tone})">{item.count} {item.label}</span>
                        {/each}
                    </span>
                    <span class="text-sm text-muted">My file</span>
                </button>
            </Card>
        {/if}
        {#if side === 0 && loaded && !column.length && !reminders.length}
            <Card title="Your work"><p class="text-sm text-dim">Nothing is waiting for you.</p></Card>
        {/if}
        {#each column as group (group.label)}
            {@const openWarrants = group === openGroup}
            <Card class={openWarrants ? 'wanted-list' : ''} title={group.label} count={openWarrants ? null : group.items.length}>
                {#snippet actions()}
                    {#if openWarrants && getPage('people-warrants')}
                        <button class="text-sm font-semibold text-muted hover:text-text" onclick={() => open('people-warrants', { open: true })}>View all</button>
                    {:else if group.type === 'icu'}
                        <button class="text-sm font-semibold text-muted hover:text-text" onclick={() => open('medical', { view: 'icu' })}>View all</button>
                    {/if}
                {/snippet}
                {#each group.items as item}
                    <button class="row" class:warrant-row={group.type === 'warrant'} onclick={() => visit(group, item)}>
                        {#if group.type === 'warrant'}
                            {@const person = item.warrant}
                            <Avatar src={person?.photo} name={person?.name ?? ''} size={openWarrants ? 64 : 48} />
                            <span class="min-w-0 flex-1">
                                <span class="block truncate text-base font-bold">{person?.name ?? 'Identity unavailable'}</span>
                                <span class="block truncate text-[13px] font-semibold" class:search-warrant={person?.kind === 'Search'} class:arrest={person?.kind === 'Arrest' && openWarrants}>
                                    {person?.kind ? person.kind + ' warrant' : 'Warrant'}{!openWarrants && item.note ? ' · ' + item.note : ''}
                                </span>
                                <span class="block truncate text-sm text-muted" title={item.title}>{item.title}</span>
                            </span>
                        {:else}
                            <Icon name={group.type === 'icu' ? 'plus' : item.icon ?? recordType(group.type)?.icon} size={16} class="flex-none text-dim" />
                            <span class="min-w-0 flex-1 truncate text-sm font-semibold" title={item.title}>{item.title}</span>
                            {#if item.note}<span class="max-w-[45%] truncate text-[13px] text-muted">{item.note}</span>{/if}
                        {/if}
                    </button>
                {/each}
            </Card>
        {/each}
    </div>
    {/if}
{/each}

<style>
    .arrest { color: var(--tone-red); }
    .search-warrant { color: var(--tone-amber); }
</style>
