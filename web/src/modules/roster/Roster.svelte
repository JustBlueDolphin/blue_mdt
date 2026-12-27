<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { throttledReload } from '$lib/reload.js'
    import { getPage } from '$lib/registry.js'
    import { call, onPush } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { consumeIntent, open, router } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { serviceFor } from '$lib/services.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import StatusPill from '$lib/components/StatusPill.svelte'
    import MemberEditor from './MemberEditor.svelte'

    let { tab } = $props()
    let query = $state('')
    let department = $state(null)
    let duty = $state('')
    let options = $state([])
    let table = $state()
    let selected = $state(null)
    let editing = $state(null)
    let request = 0
    const home = $derived(session.me?.primary)
    const training = $derived(getPage('pd') ?? getPage('staff'))
    const local = $derived(options.find(d => d.id === home))
    const current = $derived(options.find(d => d.id === department))
    const columns = $derived([
        { key: 'name', label: 'Staff member' },
        ...(router.dock ? [] : [
            { key: 'department', label: 'Department', width: '21%' },
            { key: 'role', label: 'Role', width: '18%' },
        ]),
        { key: 'status', label: 'Duty', width: router.dock ? '104px' : '15%' },
        ...(router.dock ? [] : [{ key: 'lastSeen', label: 'Last seen', width: '12%' }]),
        { key: 'actions', label: '', width: router.dock ? '90px' : '116px', align: 'right' },
    ])

    async function load({ page, perPage }) {
        const id = ++request
        const result = await call('roster.list', {
            page, perPage, query: query.trim().slice(0, 48), department,
            online: duty === 'online', duty: duty === 'on' || duty === 'off' ? duty : null,
        })
        if (id === request) {
            options = result.departmentOptions ?? []
            if (department && !options.some(d => d.id === department)) department = null
        }
        return result
    }
    function show(row) {
        if (row.canOpen && getPage('officer')) open('officer', { citizenid: row.citizenid })
        else selected = row
    }
    function reset() {
        query = duty = ''
        department = null
        table?.reload(1)
    }
    $effect(() => {
        const link = consumeIntent(tab.key)
        if (link?.department) department = link.department
    })
    $effect(() => {
        session.me?.citizenid
        session.policyGeneration
        request++
        selected = editing = null
        untrack(() => table?.reload(1))
    })
    $effect(() => {
        const reload = throttledReload(() => table?.reload())
        const stops = ['units.changed', 'management.changed', 'policy.changed', 'records.changed', 'roster.changed'].map(name => onPush(name, reload))
        return () => { stops.forEach(stop => stop()); reload.cancel() }
    })
</script>

<div class="page roster">
    <header class="card head">
        <div class="min-w-0 flex-1">
            <h1>Department of Public Safety</h1>
            <div class="facts">
                <span>Staff roster</span>
                {#if current}<Dept of={current} /><span>{current.name}</span>
                {:else if options.length}<span>{options.length} {options.length === 1 ? 'department' : 'departments'}</span>{/if}
            </div>
        </div>
        <div class="flex flex-wrap items-center gap-2">
            <Button variant="subtle" onclick={() => open('guide', { guide: serviceFor(current ?? local).short })}>Department guide</Button>
            {#if training}
                <Button variant="subtle" onclick={() => open(training.id)}>{training.title}</Button>
            {/if}
            {#if getPage('permissions')}
                <Button variant="subtle" onclick={() => open('permissions', { department: session.me?.superadmin && department || home })}>Permissions</Button>
            {/if}
        </div>
    </header>
    <div class="filters">
        <label>
            <span class="sr-only">Department</span>
            <select aria-label="Department" data-no-draft bind:value={department}>
                <option value={null}>All departments</option>
                {#each options as d (d.id)}<option value={d.id}>{d.short} · {d.name}</option>{/each}
            </select>
        </label>
        {#if local && options.length > 1}
            <button class="mine" aria-pressed={department === home} onclick={() => department = department === home ? null : home}>
                {department === home ? 'All departments' : 'My department'}
            </button>
        {/if}
        <select aria-label="Duty filter" data-no-draft bind:value={duty}>
            <option value="">All statuses</option>
            <option value="on">On duty</option>
            <option value="off">Off duty</option>
            <option value="online">Online only</option>
        </select>
        <div class="min-w-0 flex-1"></div>
        <SearchInput bind:value={query} placeholder="Name, callsign or ID" class="staff-search" delay={200} onsearch={() => table?.reload(1)} />
        {#if query || department || duty}<button class="reset" onclick={reset}>Reset</button>{/if}
    </div>
    <DataTable bind:this={table} {columns} {load} key={`${department}:${duty}`} rowKey="key" onrowclick={show}
        empty={query || department || duty ? 'No staff match. Try another name, role or callsign, or reset the filters.' : 'No staff are visible in this roster.'}>
        {#snippet cell(row, column)}
            {#if column.key === 'name'}
                <div class="flex items-center gap-3">
                    {#if !router.dock}<Avatar src={row.photo} name={row.name} size={36} />{/if}
                    <div class="min-w-0">
                        <p class="text-[15px] font-semibold wrap-anywhere">{row.name}</p>
                        <p class="sub">
                            {#if row.callsign}<span class="callsign">{row.callsign}</span>{/if}
                            {#if row.canOpen}<span>{row.citizenid}</span>{/if}
                            {#if router.dock}<Dept of={row.department} /><span>{row.jobTitle ?? row.role ?? 'Member'}</span>{/if}
                        </p>
                    </div>
                </div>
            {:else if column.key === 'department'}
                <Dept of={row.department} />
                <p class="sub wrap-anywhere">{row.department.name}</p>
            {:else if column.key === 'role'}
                <span class="wrap-anywhere">{row.jobTitle ?? row.role ?? 'Member'}</span>
                {#if row.jobTitle && row.role && row.role !== row.jobTitle && row.canOpen}<p class="sub">Access role · {row.role}</p>{/if}
            {:else if column.key === 'status'}
                {#if row.canOpen && row.status}<StatusPill value={row.status} />
                {:else}<Badge status={row.onDuty ? { label: 'On duty', tone: 'green' } : { label: 'Off duty', tone: 'grey' }} />{/if}
            {:else if column.key === 'lastSeen'}
                <span class="text-muted">{row.online ? 'Online' : row.lastSeen ? ago(row.lastSeen) : '—'}</span>
            {:else if column.key === 'actions'}
                {#if row.canEdit}
                    <button class="edit" aria-label={'Edit ' + row.name} onclick={(event) => { event.stopPropagation(); editing = row }}>Edit</button>
                {:else}<span class="text-[13px] text-dim">{row.canOpen ? 'Profile' : 'Details'}</span>{/if}
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if editing}
    <MemberEditor row={editing} onclose={() => editing = null} onsaved={() => table?.reload()} />
{/if}
{#if selected}
    <Modal title="Directory details" width={400} draftKey={false} onclose={() => selected = null}>
        <div class="flex items-center gap-3">
            <Avatar name={selected.name} size={42} />
            <div>
                <h3 class="text-base font-semibold">{selected.name}</h3>
                <p class="sub">{selected.jobTitle ?? selected.role ?? 'Member'}{selected.callsign ? ' · ' + selected.callsign : ''}</p>
            </div>
        </div>
        <div class="flex flex-wrap items-center gap-2"><Dept of={selected.department} /> {selected.department.name}</div>
        <p class="text-sm">{selected.onDuty ? 'On duty' : 'Off duty'}</p>
        <p class="text-sm text-muted">Only the directory listing is available to your role.</p>
        {#snippet footer()}<Button onclick={() => selected = null}>Done</Button>{/snippet}
    </Modal>
{/if}

<style>
    .roster { container-type: inline-size; }
    .filters { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
    .filters label { min-width: 0; max-width: 100%; }
    select, .mine, .edit, .reset { height: 36px; padding: 0 12px; font-size: 14px; }
    select { width: auto; max-width: 100%; }
    label select { width: min(320px, 100%); text-overflow: ellipsis; }
    .filters :global(.staff-search) { width: min(290px, 100%); }
    .mine, .edit { background: var(--card-hover); color: var(--text); border-radius: var(--radius-sm); font-weight: 600; }
    .reset { color: var(--text-muted); }
    .edit { height: 30px; font-size: 13px; }
    .mine:hover, .edit:hover, .reset:hover { background: var(--chosen); color: var(--text); }
    .callsign { font: 500 13px/1.5 var(--font-mono); color: var(--tone-blue); }
    .roster :global(table) { table-layout: fixed; }
    :global(.narrow [data-mdt-page]) .roster :global(table) { min-width: 0; }
    @container (max-width: 940px) {
        .filters label { flex: 1 1 60%; }
        label select { width: 100%; }
        .filters :global(.staff-search) { flex: 1 1 40%; }
        .filters > div:empty { display: none; }
        .roster :global(td), .roster :global(th) { padding-left: 6px; padding-right: 6px; }
        .roster :global(td:last-child) { padding-right: 26px; }
        .roster :global(.sub) { flex-wrap: wrap; overflow-wrap: anywhere; }
    }
</style>
