<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { onPush } from '$lib/api.js'
    import { throttledReload } from '$lib/reload.js'
    import { getPage } from '$lib/registry.js'
    import { consumeIntent, open, router } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import { trainingCall, trainingChannel, trainingDepartment } from './scope.js'
    import { problem } from './common.js'
    import { accessLost, canContinue } from './dialog.js'
    import Personnel from './Personnel.svelte'
    import Catalog from './Catalog.svelte'
    import Entry from './Entry.svelte'
    import Employment from './Employment.svelte'
    import PayGrades from './PayGrades.svelte'
    import Guide from '../roster/Guide.svelte'

    let { tab } = $props()
    const home = $derived(trainingDepartment())
    const department = $derived(home?.id)
    const service = $derived(home?.type)
    const viewer = $derived(session.me?.citizenid)
    const job = $derived(session.me?.job)
    const grade = $derived(session.me?.grade)
    const police = $derived(home?.type === 'police')
    const title = $derived(police ? 'PD Command' : 'Department training')
    const sections = [{ value: 'personnel', label: 'Personnel' }, { value: 'catalog', label: 'Certifications' },
        { value: 'guide', label: 'Guide' }]
    let guide = $state(null)
    let section = $state('personnel')
    let filter = $state('all')
    let certificate = $state(null)
    let specialtyRank = $state(null)
    let target = $state(null)
    let search = $state('')
    let query = $state('')
    let page = $state(1)
    let data = $state(null)
    let error = $state(null)
    let loading = $state(false)
    let selected = $state(null)
    let revision = $state(0)
    let dialog = $state(null)
    let updated = $state(null)
    let listNode = $state()
    const visible = $derived(tab.key === router.active && session.open)
    const chosen = $derived(data?.catalog.find(c => c.id === certificate))
    const queue = $derived(data ? [
        { id: 'all', title: 'All personnel', count: data.summary.members, icon: 'users', tone: 'blue' },
        { id: 'due', title: 'Due in 30 days', count: data.summary.due, icon: 'clock', tone: 'amber' },
        { id: 'expired', title: 'Expired', count: data.summary.expired, icon: 'alert', tone: 'red' },
        { id: 'followup', title: data.can.train || data.can.manage ? 'Follow-ups' : 'My follow-ups',
            count: data.summary.followup, icon: 'book', tone: 'green' },
    ] : [])

    function refresh() { revision++ }
    function personnel(next = 'all', id = null, cid = null, level = null) {
        section = 'personnel'
        updated = null
        filter = next
        certificate = id
        specialtyRank = level
        page = 1
        target = cid
        search = query = cid || ''
        selected = null
        if (listNode) listNode.scrollTop = 0
        refresh()
    }
    function find(term) {
        if (term !== search) return
        updated = null
        if (term !== target) target = null
        query = term.trim().slice(0, 64)
        page = 1
        if (listNode) listNode.scrollTop = 0
    }
    function edit(kind, item = null, draft = null) { dialog = { kind, item, draft } }
    function switchPage(next) {
        page = next
        if (listNode) listNode.scrollTop = 0
    }

    $effect(() => {
        const link = consumeIntent(tab.key)
        if (!link) return
        if (link.guide) {
            guide = link.guide
            section = 'guide'
            return
        }
        untrack(() => personnel('all', null, link.citizenid))
    })
    $effect(() => {
        // A policy refresh can replace the session object without changing this desk.
        // Keep a draft for the same officer and job until the refreshed rights are known.
        department
        service
        viewer
        job
        grade
        data = dialog = updated = null
    })
    $effect(() => { session.policyGeneration; updated = null })
    $effect(() => {
        if (!visible || !department) return
        revision
        session.generation
        const payload = { department, filter, query, page, perPage: 20,
            ...(certificate ? { certificate } : {}), ...(specialtyRank ? { specialtyRank } : {}), ...(target ? { citizenid: target } : {}) }
        let current = true
        loading = true
        trainingCall('overview', payload).then(async next => {
            if (!current) return
            const pending = dialog
            if (pending) {
                const allowed = await canContinue(pending, next, citizenid =>
                    trainingCall('file', { department: payload.department, citizenid, perPage: 1 }))
                if (!current) return
                if (!allowed && dialog === pending) {
                    dialog = null
                    toast('This action is no longer available. The form has closed.', 'error')
                }
            }
            if (!next.rows.length && next.page > 1) {
                page = Math.max(1, Math.ceil(next.total / next.perPage))
                return
            }
            error = null
            data = next
            if (!next.rows.some(row => row.citizenid === selected)) {
                selected = next.rows[0]?.citizenid ?? null
            }
        }).catch(err => {
            if (!current) return
            data = null
            if (!dialog?.item?.file || accessLost(err)) dialog = null
            error = problem(err)
        }).finally(() => { if (current) loading = false })
        return () => { current = false }
    })
    $effect(() => {
        if (!visible) return
        const reload = throttledReload(refresh, 350)
        const off = [trainingChannel() + '.changed', 'management.changed', 'policy.changed', 'units.changed'].map(event => onPush(event, reload))
        return () => { reload.cancel(); off.forEach(fn => fn()) }
    })
</script>

<div class="page command">
    <header class="card head">
        <div class="flex-1">
            <h1>{title}</h1>
            <div class="facts">
                <Dept of={home} />
                <span>{home?.name}</span>
            </div>
        </div>
        <nav aria-label={title} class="flex flex-wrap items-center gap-2">
            <Chips options={sections} all={null} value={section} onchange={value => section = value} />
            <div class="links">
                {#if police && data?.can.hire}
                    <Button size={router.dock ? 'sm' : 'md'} onclick={() => edit('hire')}><Icon name="plus" size={15} />Hire officer</Button>
                {/if}
                {#if police && data?.can.pay}
                    <Button variant="subtle" size={router.dock ? 'sm' : 'md'} onclick={() => edit('pay')}><Icon name="list" size={15} />Ranks and pay</Button>
                {/if}
                {#if data?.can.roles && getPage('management')}
                    <Button variant="subtle" size={router.dock ? 'sm' : 'md'} onclick={() => open('management', { section: 'roles', department })}><Icon name="shield" size={15} />Roles</Button>
                {/if}
                {#if data?.can.permissions && getPage('permissions')}
                    <Button variant="subtle" size={router.dock ? 'sm' : 'md'} onclick={() => open('permissions', { department })}><Icon name="lock" size={15} />Permissions</Button>
                {/if}
                {#if getPage('sops')}
                    <Button variant="subtle" size={router.dock ? 'sm' : 'md'} onclick={() => open('sops')}><Icon name="book" size={15} />SOPs</Button>
                {/if}
            </div>
        </nav>
    </header>

    {#if error}
        <div class="flex items-center gap-3 text-sm"><p role="alert" class="text-danger">{error}</p>
            <Button onclick={() => personnel()}>Try again</Button>
        </div>
    {:else if !data}
        <p class="text-sm text-dim" role="status">Loading personnel…</p>
    {:else if section === 'catalog'}
        <Catalog {data} {edit} {personnel} />
    {:else if section === 'guide'}
        <Guide bind:code={guide} {data} {edit} {personnel} />
    {:else}
        <div class="queues" role="group" aria-label="Personnel filters">
            {#each queue as q (q.id)}
                <button aria-pressed={!certificate && filter === q.id} style="--tone: var(--tone-{q.tone})" onclick={() => personnel(q.id)}>
                    <Icon name={q.icon} />
                    <span>{q.title}</span>
                    <strong>{q.count}</strong>
                </button>
            {/each}
        </div>
        <div class="desk">
            <section class="directory card" aria-label={police ? 'Officers' : 'Staff'} aria-busy={loading}>
                <div class="flex items-center gap-2">
                    <SearchInput class="min-w-0 flex-1" placeholder="Name, callsign or rank" delay={220} bind:value={search} onsearch={find} />
                    <button class="top-button" title="My file" aria-label="My file" onclick={() => personnel('all', null, session.me.citizenid)}><Icon name="user" /></button>
                </div>
                {#if chosen}
                    <button class="flex items-center justify-between gap-2 text-left text-sm text-muted" onclick={() => personnel()}>
                        <span class="wrap-anywhere">{chosen.name}{filter === 'expired' ? ' · Expired' : filter === 'due' ? ' · Due in 30 days' : ''}</span>
                        <Icon name="x" size={15} />
                    </button>
                    {#if chosen.ranks?.length}
                        <div class="flex items-center gap-2">
                            <select class="h-9 min-w-0 flex-1 px-2 text-sm" aria-label="Filter by unit rank" data-no-draft
                                value={specialtyRank ?? ''} onchange={event => personnel(filter, chosen.id, null, Number(event.currentTarget.value) || null)}>
                                <option value="">All unit ranks</option>
                                {#each chosen.ranks as _, i}
                                    {@const index = chosen.ranks.length - i - 1}
                                    <option value={index + 1}>{chosen.ranks[index]}</option>
                                {/each}
                            </select>
                            {#if chosen.rankLimit && !chosen.archived}
                                <Button size="sm" variant="subtle" onclick={() => edit('enrol', chosen)}>Add member</Button>
                            {/if}
                        </div>
                    {/if}
                {/if}
                {#if updated && !data.rows.some(r => r.citizenid === updated.citizenid)}
                    <button class="flex items-center justify-between gap-2 text-left text-sm text-muted hover:text-text" onclick={() => personnel('all', null, updated.citizenid)}>
                        <span class="wrap-anywhere">View {updated.name}’s updated file</span>
                        <Icon name="right" size={14} />
                    </button>
                {/if}
                {#if data.rows.length > 1}
                    <select class="pick-officer h-9 w-full min-w-0 px-2 text-sm" aria-label={police ? 'Choose officer' : 'Choose member'} data-no-draft bind:value={selected}>
                        {#each data.rows as officer (officer.citizenid)}
                            <option value={officer.citizenid}>{officer.name} · {officer.specialtyTitle ? officer.specialtyTitle + ' · ' : ''}{officer.callsign || officer.citizenid}{officer.jobTitle ? ' · ' + officer.jobTitle : ''}{officer.expired ? ' · Expired' : officer.due ? ' · Due' : officer.followup ? ' · Follow-up' : ''}</option>
                        {/each}
                    </select>
                {/if}
                <div class="officers" bind:this={listNode}>
                    {#each data.rows as officer (officer.citizenid)}
                        <button aria-pressed={selected === officer.citizenid} onclick={() => selected = officer.citizenid}>
                            <Avatar src={officer.photo} name={officer.name} size={35} />
                            <span class="min-w-0 flex-1">
                                <span class="block truncate text-sm font-semibold">{officer.name}</span>
                                {#if officer.specialtyTitle}<span class="block truncate text-[13px] font-semibold text-muted">{officer.specialtyTitle}</span>{/if}
                                <span class="sub">
                                    <span class:online={officer.online && officer.status !== 'offduty'}>{officer.callsign || officer.citizenid}</span>
                                    {#if officer.jobTitle}<span>{officer.jobTitle}</span>{/if}
                                </span>
                            </span>
                            {#if officer.expired}
                                <Badge status={{ label: officer.expired + ' expired', tone: 'red' }} />
                            {:else if officer.due}
                                <Badge status={{ label: officer.due + ' due', tone: 'amber' }} />
                            {:else if officer.followup}
                                <Badge status={{ label: 'Follow-up', tone: 'blue' }} />
                            {/if}
                        </button>
                    {:else}
                        <p role="status" class="p-2 text-sm text-muted">{query ? 'No matching members.' : 'No members in this queue.'}</p>
                    {/each}
                </div>
                {#if data.total > data.perPage}
                    <Pagination page={data.page} total={data.total} perPage={data.perPage} onchange={switchPage} />
                {/if}
            </section>
            {#if selected}
                {#key selected}
                    <Personnel {data} {department} {certificate} citizenid={selected} {visible} {revision} {refresh} {edit} {loading} />
                {/key}
            {:else}
                <div class="card items-center justify-center gap-3 p-6 text-center text-sm text-muted">
                    {#if !data.summary.members}
                        <p>No visible staff have a job in this department.</p>
                    {:else}
                        <p>{query || chosen ? 'Try another name or clear the filter.' : 'No outstanding items here.'}</p>
                        <Button variant="subtle" onclick={() => personnel()}>Show all personnel</Button>
                    {/if}
                </div>
            {/if}
        </div>
    {/if}
    {#if police && dialog?.kind === 'pay'}
        <PayGrades {department} onclose={() => dialog = null} onsaved={refresh} />
    {:else if police && (dialog?.kind === 'hire' || dialog?.kind === 'employment')}
        <Employment {department} citizenid={dialog.item?.file.member.citizenid}
            onclose={() => dialog = null}
            onroles={data?.can.assign && dialog.item?.reviewRoles && selected === dialog.item.file.member.citizenid
                ? () => { dialog.item.reviewRoles(); dialog = null } : null}
            onsaved={({ action, citizenid }) => {
                dialog = null
                if (action === 'fire') personnel()
                else if (action === 'hire') personnel('all', null, citizenid)
                else refresh()
            }} />
    {:else if dialog}
        {#key dialog}
            <Entry {department} {dialog} checking={loading} checkFailed={!!error} retry={refresh}
                onclose={() => dialog = null} onsaved={member => { updated = member; refresh() }} />
        {/key}
    {/if}
</div>

<style>
    .command { container-type: inline-size; gap: 12px; }
    .links { display: flex; flex-wrap: wrap; gap: 8px; }
    .links:empty, .pick-officer { display: none; }
    .queues { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px; }
    .queues button {
        display: flex; align-items: center; gap: 10px; padding: 12px 16px; text-align: left;
        line-height: 1.3; font-size: 14px; font-weight: 600; color: var(--tone);
        border-radius: var(--radius); background: var(--card);
    }
    .queues span { color: var(--text); }
    .queues strong { margin-left: auto; font-size: 21px; font-variant-numeric: tabular-nums; }
    .queues button:hover, .officers button:hover { background: var(--card-hover); }
    .queues button[aria-pressed=true] { background: var(--card-hover); box-shadow: inset 0 -3px var(--tone); }
    .desk { display: grid; grid-template-columns: clamp(312px, 28%, 416px) minmax(0, 1fr); gap: 12px; min-height: 0; flex: 1; }
    .directory { min-height: 0; padding: 12px; gap: 10px; }
    .officers { overflow-y: auto; flex: 1; min-height: 0; }
    .officers button { display: flex; align-items: center; gap: 10px; width: 100%; text-align: left; padding: 11px 9px; border-radius: var(--radius-sm); }
    .officers button[aria-pressed=true] { background: var(--chosen); }
    .officers button[aria-pressed=true] .sub { color: var(--text); }
    .online { color: var(--tone-green); }
    @container (max-width: 800px) {
        .queues { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px; }
        .queues button { padding: 7px 10px; font-size: 13px; }
        .queues strong { font-size: 17px; }
        .desk { display: flex; flex: none; flex-direction: column; }
        .pick-officer { display: block; }
        .pick-officer + .officers { display: none; }
        .officers { flex: none; }
        .officers button { padding: 5px 9px; }
        .directory { padding: 10px; gap: 6px; }
    }
    @container (max-width: 510px) {
        .links { gap: 5px; }
        .links :global(svg) { display: none; }
    }
    :global(.narrow) .command { overflow-y: auto; }
</style>
