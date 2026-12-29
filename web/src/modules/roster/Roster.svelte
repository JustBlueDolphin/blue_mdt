<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { throttledReload } from '$lib/reload.js'
    import { getPage } from '$lib/registry.js'
    import { call, errorText, onPush } from '$lib/api.js'
    import { website } from '$lib/browser.js'
    import { ago, status } from '$lib/format.js'
    import { consumeIntent, open, router } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { serviceFor } from '$lib/services.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import MemberEditor from './MemberEditor.svelte'
    import UnitBoard from './UnitBoard.svelte'
    import { radioStatus, readRoster } from './roster.js'

    let { tab } = $props()
    let board = $state(true)
    let search = $state('')
    let query = $state('')
    let department = $state(null)
    let duty = $state('')
    let options = $state.raw([])
    let result = $state.raw(null)
    let loading = $state(false)
    let failure = $state('')
    let online = $state(true)
    let selected = $state.raw(null)
    let editing = $state.raw(null)
    let perPage = $state(25)
    let sizes = $state.raw([10, 25, 50])
    let scroller = $state()
    let page = 1
    let request = 0
    let queued = false

    const home = $derived(session.me?.primary)
    const officer = $derived(getPage('officer'))
    const training = $derived(getPage('pd') ?? getPage('staff'))
    const local = $derived(options.find(d => d.id === home))
    const current = $derived(options.find(d => d.id === department))
    const mine = $derived(department === home ? 'All departments' : 'My department')
    const viewer = $derived({ id: session.me?.citizenid, generation: session.generation, policy: session.policyGeneration })
    const connected = $derived(session.open && !!viewer.id && (!website || online))
    const filters = $derived({ board, department, query, duty })
    const filtered = $derived(search.trim() || department || (!board && duty))
    const first = $derived(result ? (result.page - 1) * result.perPage + 1 : 0)

    async function load(to = page, size = perPage) {
        if (!connected || router.active !== tab.key) return
        const id = ++request
        const live = () => id === request
        failure = ''
        loading = true
        try {
            const data = await readRoster(args => call('roster.list', args), { ...filters, page: to, perPage: size }, live)
            if (!live()) return
            options = Array.isArray(data.departmentOptions) ? data.departmentOptions : []
            if (department && !options.some(d => d.id === department)) {
                department = null
                return
            }
            if (!board) {
                if (page !== data.page || result?.perPage !== data.perPage) scroller?.scrollTo(0, 0)
                page = data.page
                perPage = data.perPage
                if (size > perPage) sizes = [...sizes.filter(n => n < perPage), perPage]
            }
            result = data
            if (selected) selected = data.rows.find(row => row.key === selected.key) ?? null
        } catch (err) {
            if (!live()) return
            result = selected = null
            failure = errorText(err)
        } finally {
            if (live()) {
                loading = false
                if (queued) {
                    queued = false
                    load()
                }
            }
        }
    }

    function refresh() {
        // A burst of unit pushes must not restart a large board halfway through.
        if (loading) queued = true
        else load()
    }
    function show(row) {
        if (row.canOpen && officer) open('officer', { citizenid: row.citizenid })
        else selected = row
    }
    function reset() {
        search = query = duty = ''
        department = null
    }
    function move(event) {
        if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return
        event.preventDefault()
        const row = event.currentTarget.closest('tr')
        const next = event.key === 'ArrowDown' ? row.nextElementSibling : row.previousElementSibling
        next?.querySelector('button')?.focus()
    }

    $effect(() => {
        const link = consumeIntent(tab.key)
        if (link?.onDuty) {
            reset()
            board = true
        } else if (link?.department) department = link.department
    })
    $effect(() => {
        const value = search.trim()
        if (!value) { query = ''; return }
        const timer = setTimeout(() => query = value, 200)
        return () => clearTimeout(timer)
    })
    $effect(() => {
        viewer
        options = []
        selected = editing = null
    })
    $effect(() => {
        viewer
        filters
        connected
        page = 1
        result = null
        failure = ''
    })
    $effect(() => {
        viewer
        filters
        if (!connected || router.active !== tab.key) return
        untrack(() => load())
        const reload = throttledReload(refresh)
        const stops = ['units.changed', 'management.changed', 'policy.changed', 'records.changed', 'roster.changed']
            .map(name => onPush(name, reload))
        return () => {
            request++
            queued = false
            stops.forEach(stop => stop())
            reload.cancel()
        }
    })
</script>

<svelte:window bind:online />

{#snippet dutyLabel(row)}
    {@const value = radioStatus(row)}
    {@const radio = value && status(value)}
    <span class="duty" data-status={value || (row.onDuty ? 'on' : 'off')}
        style:--signal={radio ? 'var(--tone-' + radio.tone + ', var(--text-dim))' : undefined}>
        {radio ? radio.label : row.onDuty ? 'On duty' : 'Off duty'}
    </span>
{/snippet}

{#snippet position(row)}
    {row.jobTitle ?? row.role ?? 'Member'}
    {#if row.canOpen && row.jobTitle && row.role && row.role !== row.jobTitle}
        <small>Access role · {row.role}</small>
    {/if}
{/snippet}

{#snippet identity(row)}
    <Avatar src={row.canOpen ? row.photo : null} name={row.name} size={36} />
    <span class="names">
        <strong>{row.name}</strong>
        <span class="meta">
            {#if row.callsign}<span class="compact-callsign">{row.callsign}</span>{/if}
            {#if row.canOpen}<span>{row.citizenid}</span>{/if}
            <span class="compact-dept">{row.department.short}</span>
        </span>
        <span class="compact-role">{@render position(row)}</span>
    </span>
{/snippet}

<div class="page roster" data-mdt-list>
    <header>
        <div class="title">
            <p>{current?.name ?? 'Department of Public Safety'}</p>
            <h1>Staff roster</h1>
        </div>
        <div class="links">
            <button onclick={() => open('guide', { guide: serviceFor(current ?? local).short })}>
                <Icon name="book" size={16} />Department guide
            </button>
            {#if training}
                <button onclick={() => open(training.id)}><Icon name="shield" size={16} />{training.title}</button>
            {/if}
            {#if getPage('permissions')}
                <button onclick={() => open('permissions', { department: session.me?.superadmin && department || home })}>
                    <Icon name="lock" size={15} />Permissions
                </button>
            {/if}
        </div>
        <div class="summary" aria-live="polite">
            {#if filtered}<button class="reset" onclick={reset}>Reset filters</button>{/if}
            {#if result && connected}
                <span><strong>{result.onDuty}</strong> on duty</span>
                <span><strong>{result.all}</strong> total</span>
            {/if}
        </div>
    </header>

    <div class="filters" class:board>
        <div class="department">
            <label>
                <select aria-label="Department" data-no-draft bind:value={department}>
                    <option value={null}>All departments</option>
                    {#each options as d (d.id)}<option value={d.id}>{d.short} · {d.name}</option>{/each}
                </select>
                <Icon name="down" size={17} />
            </label>
            {#if local && options.length > 1}
                <button class="mine" aria-label={mine} title={mine} aria-pressed={department === home}
                    onclick={() => department = department === home ? null : home}>
                    <Icon name="users" size={18} />
                </button>
            {/if}
        </div>
        <label class="search">
            <Icon name="search" size={18} />
            <input type="search" aria-label="Search roster" data-no-draft maxlength="48" bind:value={search}
                placeholder={board ? 'Search roster' : 'Name, callsign or ID'}
                onkeydown={event => { if (event.key === 'Enter') query = search.trim() }} />
        </label>
        {#if !board}
            <label class="status-filter">
                <select aria-label="Duty filter" data-no-draft bind:value={duty}>
                    <option value="">All statuses</option>
                    <option value="on">On duty</option>
                    <option value="off">Off duty</option>
                    <option value="online">Online only</option>
                </select>
                <Icon name="down" size={17} />
            </label>
        {/if}
        <div class="switch" role="group" aria-label="Roster view">
            <button aria-pressed={board} onclick={() => board = true}><Icon name="dashboard" />Board</button>
            <button aria-pressed={!board} onclick={() => board = false}><Icon name="list" />List</button>
        </div>
    </div>

    {#if !connected}
        <div class="message" role="status">
            <Icon name="radio" size={32} />
            Roster disconnected. Reconnect to see current staff.
        </div>
    {:else if failure}
        <div class="message" role="alert">
            <Icon name="alert" size={32} />
            <p>Could not load the roster. {failure}</p>
            <button onclick={() => load()}>Try again</button>
        </div>
    {:else if !result}
        <div class="message" role="status">Loading {board ? 'on-duty units' : 'staff'}…</div>
    {:else if !(board ? result.all : result.total)}
        <div class="message" role="status">
            <Icon name="users" size={32} />
            {#if filtered}
                No staff match these filters.
                <button onclick={reset}>Clear filters</button>
            {:else}
                No staff are visible in this roster.
            {/if}
        </div>
    {:else if board}
        <UnitBoard rows={result.rows} {dutyLabel} onopen={show} onlist={filter => { duty = filter; board = false }} />
    {:else}
        <div class="scroller" bind:this={scroller} aria-busy={loading}>
            <table aria-label="Staff list">
                <thead>
                    <tr>
                        <th>Staff member</th>
                        <th class="callsign">Callsign</th>
                        <th class="dept">Department</th>
                        <th class="position">Role</th>
                        <th class="state">Duty</th>
                        <th class="last">Last seen</th>
                        <th class="actions"><span class="sr-only">Actions</span></th>
                    </tr>
                </thead>
                <tbody>
                    {#each result.rows as row (row.key)}
                        {@const seen = row.online ? 'Online' : row.canOpen && row.lastSeen ? ago(row.lastSeen) : '—'}
                        <tr>
                            <td>
                                <button class="person" onclick={() => show(row)} onkeydown={move}
                                    title={row.canOpen && officer ? 'Open profile' : 'Directory details'}>
                                    {@render identity(row)}
                                </button>
                            </td>
                            <td class="callsign">{row.callsign || '—'}</td>
                            <td class="dept"><Dept of={row.department} /><small>{row.department.name}</small></td>
                            <td class="position">{@render position(row)}</td>
                            <td class="state">{@render dutyLabel(row)}<small class="compact-seen">{seen}</small></td>
                            <td class="last">{seen}</td>
                            <td class="actions">
                                <div>
                                    {#if row.canEdit}
                                        <button class="edit" aria-label={'Edit ' + row.name} title={'Edit ' + row.name} onclick={() => editing = row}>
                                            <Icon name="edit" size={16} /><span>Edit</span>
                                        </button>
                                    {/if}
                                    <Icon name="right" size={16} />
                                </div>
                            </td>
                        </tr>
                    {/each}
                </tbody>
            </table>
        </div>
        <footer>
            <select aria-label="Rows per page" data-no-draft bind:value={perPage} onchange={event => load(1, Number(event.currentTarget.value))}>
                {#each sizes as size}<option value={size}>{size} per page</option>{/each}
            </select>
            <div class="pager">
                <span aria-live="polite">{first}–{first + result.rows.length - 1} of {result.total}</span>
                <button aria-label="Previous page" disabled={loading || result.page <= 1} onclick={() => load(result.page - 1)}>
                    <Icon name="left" size={16} />
                </button>
                <button aria-label="Next page" disabled={loading || result.page * result.perPage >= result.total} onclick={() => load(result.page + 1)}>
                    <Icon name="right" size={16} />
                </button>
            </div>
        </footer>
    {/if}
</div>

{#if editing?.canEdit}
    <MemberEditor row={editing} onclose={() => editing = null} onsaved={refresh} />
{/if}
{#if selected && connected}
    <Modal title="Directory details" width={400} draftKey={false} onclose={() => selected = null}>
        <div class="flex items-center gap-3">
            <Avatar src={selected.canOpen ? selected.photo : null} name={selected.name} size={46} />
            <div>
                <h3 class="text-base font-semibold wrap-anywhere">{selected.name}</h3>
                <p class="sub">{selected.jobTitle ?? selected.role ?? 'Member'}{selected.callsign ? ' · ' + selected.callsign : ''}</p>
            </div>
        </div>
        <div class="flex flex-wrap items-center gap-2"><Dept of={selected.department} /> {selected.department.name}</div>
        {@render dutyLabel(selected)}
        <p class="text-sm text-muted">Only the directory listing is available to your role.</p>
        {#snippet footer()}<Button onclick={() => selected = null}>Done</Button>{/snippet}
    </Modal>
{/if}

<style>
    /* Keep both the shared Watch page queries and the roster's own breakpoints active. */
    :global(#app .tablet) .roster { container: page-space roster / inline-size; }
    .roster {
        min-width: 0;
        gap: 20px;
        padding: 22px 26px 16px;
        overflow-y: auto;
        line-height: 1.4;
        color: var(--text);
    }
    header {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto;
        align-items: center;
        flex: none;
        gap: 3px 12px;
    }
    .title { grid-row: span 2; min-width: 0; }
    .title p {
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        font-size: 15px;
        font-weight: 500;
        color: var(--text-muted);
    }
    h1 { font-size: 35px; font-weight: 700; letter-spacing: -.037em; line-height: 1.17; }
    .links, .summary, .filters, .department, .switch, .person, .actions div, .pager, footer,
    .links button, .switch button, .edit, .duty { display: flex; align-items: center; }
    .links, .summary { justify-content: flex-end; flex-wrap: wrap; gap: 3px 17px; }
    .links button, .reset { min-height: 28px; gap: 6px; font-size: 13px; font-weight: 600; color: var(--text-muted); }
    .links button:hover, .reset:hover { color: var(--accent-light); text-decoration: underline; }
    .summary { color: var(--text-dim); font-size: 14px; min-height: 28px; }
    .summary strong { margin-right: 3px; color: var(--text); font-size: 16px; font-weight: 650; }
    .summary span + span { border-left: 1px solid var(--border-strong); padding-left: 17px; }
    .summary strong, .pager { font-variant-numeric: tabular-nums; }
    .filters { flex: none; gap: 16px; }
    .department { flex: 1 1 230px; min-width: 0; max-width: 365px; }
    .department label { flex: 1; }
    .status-filter { flex: 0 1 178px; min-width: 128px; }
    label { display: flex; position: relative; min-width: 0; align-items: center; }
    label :global(svg) { position: absolute; right: 12px; pointer-events: none; color: var(--text-muted); }
    .search { flex: 2 1 245px; }
    .search :global(svg) { left: 14px; }
    input, select, .mine, .switch, .pager button {
        height: 42px;
        border: 1px solid var(--border-strong);
        border-radius: var(--radius-sm);
        background: var(--well);
        color: var(--text);
        font-size: 14px;
        font-weight: 500;
        box-shadow: none;
    }
    input, select { width: 100%; min-width: 0; text-overflow: ellipsis; }
    input { padding: 0 12px 0 41px; }
    select, input::-webkit-search-cancel-button { cursor: pointer; }
    label select { appearance: none; padding: 0 36px 0 13px; }
    input:focus, select:focus { border-color: var(--accent-light); box-shadow: 0 0 0 2px var(--accent-25); }
    .mine, .pager button { display: grid; place-items: center; width: 42px; color: var(--text-muted); }
    .department:has(.mine) select { border-radius: var(--radius-sm) 0 0 var(--radius-sm); }
    .mine { margin-left: -1px; border-radius: 0 var(--radius-sm) var(--radius-sm) 0; }
    .mine[aria-pressed=true] { background: var(--chosen); color: var(--accent-light); }
    .switch { flex: none; overflow: hidden; }
    .switch button { height: 100%; justify-content: center; padding: 0 20px; gap: 9px; font-size: 15px; font-weight: 600; color: var(--text-muted); }
    .switch button[aria-pressed=true] { background: var(--accent); color: var(--action-ink, var(--rail)); font-weight: 700; }
    .switch button:focus-visible { outline-offset: -3px; outline-color: currentColor; }
    .switch button[aria-pressed=false]:hover, .mine:hover, .pager button:hover:not(:disabled) { background: var(--card-hover); color: var(--text); }
    .message {
        display: flex;
        flex-direction: column;
        flex: 1;
        min-height: 160px;
        align-items: center;
        justify-content: center;
        gap: 14px;
        padding: 20px;
        text-align: center;
        color: var(--text-muted);
    }
    .message button { color: var(--accent-light); font-weight: 650; }
    .message button:hover { text-decoration: underline; }
    .scroller {
        flex: 1;
        min-height: 160px;
        overflow: auto;
        border-radius: var(--radius);
        border: 1px solid var(--line);
        background: var(--card);
        scrollbar-width: thin;
        scroll-padding-top: 42px;
    }
    table { width: 100%; table-layout: fixed; border-collapse: separate; border-spacing: 0; }
    :global(.narrow [data-mdt-page]) .roster table { min-width: 0; }
    th, td { padding: 8px 12px; text-align: left; overflow-wrap: anywhere; }
    th { position: sticky; top: 0; z-index: 3; height: 41px; background: var(--table-head, var(--well)); font-size: 13px; font-weight: 650; color: var(--text-muted); }
    td { height: 56px; font-size: 14px; color: var(--text-muted); }
    th, tbody tr:not(:last-child) td { border-bottom: 1px solid var(--line); }
    tbody tr { position: relative; }
    tbody tr:hover, tbody tr:focus-within { background: var(--card-hover); }
    .person { width: 100%; text-align: left; gap: 12px; }
    .person::after { content: ''; position: absolute; inset: 0; z-index: 1; }
    .person:focus-visible { outline: none; }
    .person:focus-visible::after { box-shadow: inset 0 0 0 2px var(--accent-light); }
    .names { min-width: 0; }
    .names strong { display: block; font-size: 15px; letter-spacing: -.015em; color: var(--text); }
    .meta { display: flex; flex-wrap: wrap; gap: 1px 9px; }
    small, .meta, .compact-role { font-size: 12.5px; color: var(--text-dim); }
    small { display: block; }
    .callsign { width: 12%; }
    .dept { width: 18%; }
    .position { width: 18%; }
    .state { width: 14%; }
    .last { width: 11%; }
    .actions { width: 112px; white-space: nowrap; }
    .actions div { justify-content: flex-end; gap: 5px; color: var(--text-dim); }
    .edit { position: relative; z-index: 2; justify-content: center; min-width: 32px; min-height: 32px; gap: 6px; padding: 0 6px; border-radius: var(--radius-sm); font-size: 13px; font-weight: 600; }
    .edit:hover, .edit:focus-visible { color: var(--text); background: var(--chosen); }
    .duty { gap: 8px; font-size: 14px; font-weight: 550; color: var(--text); overflow-wrap: anywhere; }
    .duty::before { content: ''; flex: none; width: 9px; height: 9px; border-radius: 50%; background: var(--signal, var(--text-dim)); }
    .duty[data-status=busy]::before { background: var(--tone-red); }
    .duty[data-status=on]::before { background: var(--tone-green); }
    .compact-seen, .compact-dept, .compact-callsign, .compact-role { display: none; }
    footer { flex: none; justify-content: space-between; flex-wrap: wrap; gap: 8px; }
    footer select { width: auto; padding: 0 9px; height: 34px; font-size: 13px; }
    .pager { margin-left: auto; gap: 7px; color: var(--text-muted); font-size: 13px; }
    .pager span { margin-right: 8px; }
    .pager button { width: 32px; height: 32px; }
    .pager button:disabled { opacity: .4; }

    @container roster (max-width: 1080px) {
        .filters { gap: 10px; }
        .switch button { padding-inline: 14px; }
        .actions { width: 67px; }
        .edit span, .last { display: none; }
        .compact-seen { display: block; }
        th, td { padding-inline: 8px; }
        .state { width: 16%; }
        .position { width: 20%; }
    }
    @container roster (max-width: 850px) {
        .department { flex-basis: 270px; }
        .status-filter { flex-basis: 160px; }
        .filters :is(input, select) { font-size: 13px; }
        .filters label select { padding-inline: 10px 30px; }
        .callsign { display: none; }
        .compact-callsign { display: inline; }
        .dept, .position { width: 21%; }
        .state { width: 18%; }
        .names strong, td, .duty { font-size: 13.5px; }
        .person { gap: 8px; }
        .title p { font-size: 14px; }
        h1 { font-size: 28px; }
        .links { gap: 2px 10px; }
        .links :global(svg) { display: none; }
        .switch button { padding-inline: 11px; font-size: 14px; }
    }
    @container roster (max-width: 695px) {
        header { grid-template-columns: minmax(0, 1fr) auto; }
        .title { grid-row: auto; }
        .links { grid-row: 2; grid-column: 1 / -1; justify-content: flex-start; }
        .summary { align-self: end; gap: 3px 9px; max-width: 168px; font-size: 13px; }
        .summary span + span { padding-left: 9px; }
        .summary strong { font-size: 14px; }
        .reset { min-height: 22px; }
        .filters { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 9px; }
        .search { grid-column: 1 / -1; grid-row: 1; }
        .department { max-width: none; }
        .switch, .board .department { grid-column: 1 / -1; }
        .switch button { flex: 1; }
        input, label select, .switch, .mine { height: 38px; font-size: 13px; }
        .mine { width: 34px; }
        .status-filter { min-width: 0; }
        .position { display: none; }
        .compact-role { display: block; }
        .state { width: 112px; }
        .dept { width: 23%; }
        .actions { width: 48px; }
        .actions div > :global(svg) { display: none; }
    }
    @container roster (max-width: 525px) {
        .dept { display: none; }
        .compact-dept { display: inline; }
        .state { width: 96px; }
        .duty { gap: 6px; font-size: 13px; }
        .duty::before { width: 7px; height: 7px; }
        th, td { padding-inline: 6px; }
        .actions { width: 43px; }
        .pager { gap: 4px; }
    }
    @container roster (max-width: 380px) {
        header { grid-template-columns: minmax(0, 1fr); }
        .summary { justify-content: flex-start; max-width: none; min-height: 20px; }
        .person :global(.grid) { display: none; }
        .state { width: 82px; }
        .links button { font-size: 12px; }
        label select { padding-left: 8px; padding-right: 24px; }
        label :global(svg) { right: 6px; }
    }
    @media (max-height: 795px), (max-width: 880px) {
        .roster { gap: 14px; padding: 16px 14px 13px; }
    }
    @media (max-height: 560px) {
        .roster { gap: 10px; padding-block: 10px; }
        h1 { font-size: 24px; }
    }
</style>
