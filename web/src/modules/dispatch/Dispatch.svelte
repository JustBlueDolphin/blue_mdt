<script>
    import { onMount } from 'svelte'
    import { Button } from '$kit'
    import { call, nui, onPush, errorText } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { toastError, confirm } from '$lib/ui.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import mapImage from './map.svg'
    import { MAP_BOUNDS } from './map.js'
    import Select from '$lib/components/Select.svelte'
    import DispatchSettings from './DispatchSettings.svelte'
    let { params = {} } = $props()
    let table = $state(), history = $state(false), selected = $state(null), map = $state({ units: [], zones: [] })
    let rows = $state([]), error = $state(''), title = $state(''), code = $state('10-90'), busy = $state(false)
    let status = $state('open'), priority = $state(2), unit = $state(''), loading = $state(false)
    let mapError = $state(''), settingsOpen = $state(false), createPriority = $state(2)
    let dismissId = $state(null), dismissReason = $state('')
    let alerts = $state([]), alertsError = $state(''), alertPage = $state(1), alertTotal = $state(0)
    let cachedPage = null, useCache = false
    const priorities = [{ value: 1, label: 'P1 - Urgent' }, { value: 2, label: 'P2 - Standard' }, { value: 3, label: 'P3 - Routine' }]
    const callStatus = {
        open: { label: 'Open', tone: 'amber' },
        responding: { label: 'Responding', tone: 'blue' },
        onscene: { label: 'On scene', tone: 'green' },
        closed: { label: 'Closed', tone: 'grey' },
        stale: { label: 'Stale', tone: 'grey' },
    }
    const statuses = ['open', 'responding', 'onscene', 'closed'].map(value => ({ value, label: callStatus[value].label }))
    const parts = $derived([
        { value: 'active', label: 'Active calls' }, { value: 'history', label: 'Call history' },
        ...(can('dispatch.manage') ? [{ value: 'settings', label: 'Settings' }] : []),
    ])
    function switchPart(value) {
        settingsOpen = value === 'settings'
        if (settingsOpen || history === (value === 'history')) return
        history = value === 'history'
        generation++
        selected = null
        loading = false
        error = ''
        cachedPage = null
        useCache = false
    }
    async function refreshAlerts() {
        try { const result = await call('dispatch.alerts', { page: alertPage, perPage: 25 }); alerts = result.rows; alertTotal = result.total; alertsError = '' }
        catch (err) { alertsError = errorText(err) }
    }
    async function accept(id) {
        busy = true
        try { const result = await call('dispatch.accept', { id }); await refreshAlerts(); table?.reload(); await select(result.id) }
        catch (err) { toastError(err) } finally { busy = false }
    }
    async function dismiss() {
        busy = true
        try { await call('dispatch.dismiss', { id: dismissId, reason: dismissReason }); dismissId = null; dismissReason = ''; await refreshAlerts() }
        catch (err) { toastError(err) } finally { busy = false }
    }
    async function changed(data) {
        if (!data.id) { table?.reload(); return }
        const requestedHistory = history
        try {
            const row = data.deleted ? null : await call('dispatch.get', { id: data.id })
            if (requestedHistory !== history) return
            if (cachedPage) {
                const included = cachedPage.rows.some(c => c.id === data.id)
                const matches = row && (['closed', 'stale'].includes(row.status) === history)
                cachedPage.rows = cachedPage.rows.filter(c => c.id !== data.id)
                if (matches && (included || cachedPage.page === 1)) cachedPage.rows.push(row)
                cachedPage.rows.sort(history ? (a,b) => String(b.created_at).localeCompare(String(a.created_at)) : (a,b) => a.priority-b.priority || String(b.created_at).localeCompare(String(a.created_at)))
                cachedPage.rows = cachedPage.rows.slice(0, cachedPage.perPage)
                if (included && !matches) cachedPage.total = Math.max(0, cachedPage.total - 1)
                if (!included && matches) cachedPage.total++
                useCache = true; table?.reload()
            }
            if (selected?.id === data.id) {
                selected = row
                if (row) { status = row.status === 'stale' ? 'open' : row.status; priority = row.priority }
            }
        } catch (err) {
            if (['no_permission', 'restricted', 'not_found'].includes(err.code ?? err)) await changed({ id: data.id, deleted: true })
            toastError(err)
        }
    }
    let generation = 0
    const columns = [{ key: 'priority', label: 'Priority', width: '75px' }, { key: 'title', label: 'Call' }, { key: 'status', label: 'Status', width: '110px' }]
    const project = (x, y) => ({ x: (x - MAP_BOUNDS.minX) / (MAP_BOUNDS.maxX - MAP_BOUNDS.minX) * 100, y: (MAP_BOUNDS.maxY - y) / (MAP_BOUNDS.maxY - MAP_BOUNDS.minY) * 100 })
    async function load(page) {
        const result = useCache && cachedPage && page.page === cachedPage.page ? structuredClone($state.snapshot(cachedPage)) : await call('dispatch.list', { ...page, history })
        useCache = false; cachedPage = result
        rows = result.rows
        return result
    }
    async function select(id) {
        const stamp = ++generation
        selected = null; loading = true; error = ''
        try {
            const result = await call('dispatch.get', { id })
            if (stamp !== generation) return
            selected = result; status = result.status === 'stale' ? 'open' : result.status; priority = result.priority
        } catch (err) { if (stamp === generation) error = errorText(err) }
        finally { if (stamp === generation) loading = false }
    }
    async function refreshMap() {
        if (!can('dispatch.map')) return
        try { map = await call('dispatch.map'); mapError = '' } catch (err) { map = { units: [], zones: [] }; mapError = errorText(err) }
    }
    async function mutate(name, data) {
        busy = true
        try { await call(name, data); table?.reload(); if (selected) await select(selected.id) }
        catch (err) { toastError(err) } finally { busy = false }
    }
    async function create() {
        busy = true
        try { const result = await call('dispatch.create', { title, code, priority: createPriority }); title = ''; table?.reload(); await select(result.id) }
        catch (err) { toastError(err) } finally { busy = false }
    }
    async function remove() {
        if (!await confirm({ title: 'Delete call', body: 'Delete this call and its history?', confirm: 'Delete call', danger: true })) return
        const id = selected.id
        selected = null
        await mutate('dispatch.delete', { id })
    }
    onMount(() => {
        refreshMap()
        const timer = setInterval(refreshMap, 5000)
        const off = onPush('dispatch.changed', changed)
        refreshAlerts()
        const alertsOff = onPush('dispatch.alertsChanged', refreshAlerts)
        const settingsOff = onPush('dispatch.settingsChanged', refreshMap)
        const fallback = setInterval(() => { table?.reload(); refreshAlerts(); if (selected) select(selected.id) }, 60000)
        const policy = onPush('policy.changed', data => {
            if (data?.record) {
                if (data.record.type === 'call') changed({ id: data.record.id })
                return
            }
            generation++; selected = null; rows = []; cachedPage = null; useCache = false
            map = { units: [], zones: [] }; table?.reload(); refreshMap(); refreshAlerts()
        })
        if (params.id) select(params.id)
        return () => { generation++; clearInterval(timer); clearInterval(fallback); off(); alertsOff(); settingsOff(); policy() }
    })
</script>

<div class="page">
    <header class="card head">
        <h1>Dispatch</h1>
        <Chips options={parts} value={settingsOpen ? 'settings' : history ? 'history' : 'active'} all={null} onchange={switchPart} />
    </header>
    {#if settingsOpen && can('dispatch.manage')}
        <DispatchSettings />
    {:else}
        <div class="cols">
            <div>
                {#if alertsError}<p class="text-sm text-danger" role="alert">{alertsError}</p>{/if}
                <Card title="Pending alerts" count={alertTotal}>
                    {#snippet actions()}<Button size="sm" variant="subtle" onclick={refreshAlerts}>Refresh alerts</Button>{/snippet}
                    {#each alerts as alert (alert.id)}
                        <div class="row flex-wrap">
                            <div class="min-w-0 flex-1 basis-36 break-words">
                                <p class="text-sm font-semibold">{alert.title}</p>
                                <p class="sub"><span>{alert.code}</span><span>{alert.origin}</span></p>
                            </div>
                            {#if can('calls.edit')}
                                <Button size="sm" disabled={busy} variant="subtle" onclick={() => { dismissId = alert.id; dismissReason = '' }}>Dismiss alert</Button>
                            {/if}
                            {#if can('calls.create')}<Button size="sm" variant="subtle" disabled={busy} onclick={() => accept(alert.id)}>Accept alert</Button>{/if}
                            {#if dismissId === alert.id}
                                <form class="flex w-full flex-wrap items-end justify-end gap-2" onsubmit={e => { e.preventDefault(); dismiss() }}>
                                    <TextField class="flex-1 basis-40" label="Dismissal reason" bind:value={dismissReason} maxlength={500} />
                                    <Button size="sm" type="button" variant="subtle" onclick={() => dismissId = null}>Cancel</Button>
                                    <Button size="sm" type="submit" variant="danger" disabled={busy || !dismissReason.trim()}>Dismiss</Button>
                                </form>
                            {/if}
                        </div>
                    {:else}<p class="text-sm text-dim">No pending alerts on this page.</p>{/each}
                    {#if alertTotal > 25 || alertPage > 1}
                        <div class="flex items-center justify-between gap-2 text-[13px] text-muted">
                            <Button size="sm" variant="subtle" disabled={alertPage <= 1} onclick={() => { alertPage--; refreshAlerts() }}>Previous alerts</Button>
                            Page {alertPage}
                            <Button size="sm" variant="subtle" disabled={alertPage * 25 >= alertTotal} onclick={() => { alertPage++; refreshAlerts() }}>Next alerts</Button>
                        </div>
                    {/if}
                </Card>
            </div>
            <div>
                {#if can('calls.create')}
                    <Card title="New call">
                        <form class="flex flex-col gap-3" onsubmit={(e) => { e.preventDefault(); create() }}>
                            <TextField label="Call title" bind:value={title} maxlength={120} />
                            <div class="grid grid-cols-2 gap-3">
                                <TextField label="Code" bind:value={code} maxlength={24} />
                                <Select label="Priority" bind:value={createPriority} options={priorities} />
                            </div>
                            <Button size="sm" class="self-end" type="submit" disabled={busy || !title.trim() || !code.trim()}>Create at my location</Button>
                        </form>
                    </Card>
                {/if}
                <DataTable class="min-h-64! [&_table]:min-w-0!" bind:this={table} {columns} {load} key={history} onrowclick={(row) => select(row.id)} empty={history ? 'No closed or stale calls.' : 'No active calls.'}>
                    {#snippet cell(row, column)}
                        {#if column.key === 'priority'}
                            <span class="font-semibold" class:text-danger={row.priority === 1}>P{row.priority}</span>
                        {:else if column.key === 'title'}
                            <p class="text-[15px] font-semibold wrap-anywhere">{row.title}</p>
                            <p class="sub wrap-anywhere">{row.code}</p>
                        {:else}
                            <Badge status={callStatus[row.status]} />
                        {/if}
                    {/snippet}
                </DataTable>
            </div>
            <div>
                {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
                {#if loading}<p role="status" class="text-sm text-muted">Loading call…</p>{/if}
                {#if selected}
                    <Card title={selected.code}>
                        {#snippet actions()}<Badge status={callStatus[selected.status]} />{/snippet}
                        <div>
                            <h3 class="text-[15px] font-semibold break-words">{selected.title}</h3>
                            <p class="sub"><span>P{selected.priority}</span><span>{Math.round(selected.x)}, {Math.round(selected.y)}</span></p>
                        </div>
                        <div class="flex flex-wrap gap-2">
                            {#if selected.canDelete}<Button size="sm" variant="danger" disabled={busy} onclick={remove}>Delete call</Button>{/if}
                            <Button size="sm" variant="subtle" disabled={busy} onclick={() => nui('dispatchWaypoint', { id: selected.id })}>Set waypoint</Button>
                            {#if selected.canEdit && selected.status !== 'closed'}
                                <Button size="sm" disabled={busy} onclick={() => mutate('dispatch.attach', { id: selected.id, detach: false })}>Respond</Button>
                            {/if}
                        </div>
                        {#if selected.canEdit}
                            <div class="flex flex-wrap items-end gap-2">
                                <Select class="flex-1" label="Status" bind:value={status} options={statuses} />
                                <Select class="flex-1" label="Call priority" bind:value={priority} options={priorities} />
                                <Button size="sm" variant="subtle" disabled={busy} onclick={() => mutate('dispatch.edit', { id: selected.id, status, priority })}>{selected.status === 'stale' ? 'Reopen call' : 'Save call'}</Button>
                            </div>
                        {/if}
                    </Card>
                    <Card title="Attached on-duty units" count={selected.units?.length ?? 0}>
                        {#if selected.canEdit && selected.status !== 'closed'}
                            <div class="flex items-end gap-2">
                                <Select class="flex-1" label="Unit" bind:value={unit} options={[{ value: '', label: 'Choose on-duty unit' }, ...map.units.map(u => ({ value: u.citizenid, label: u.callsign || u.name }))]} />
                                <Button size="sm" variant="subtle" disabled={busy || !unit} onclick={() => mutate('dispatch.attach', { id: selected.id, citizenid: unit, detach: false })}>Attach unit</Button>
                            </div>
                        {/if}
                        {#each selected.units ?? [] as officer (officer.citizenid)}
                            <div class="row">
                                <span class="min-w-0 flex-1 break-words text-sm font-semibold">{officer.callsign} {officer.name}</span>
                                {#if selected.canEdit && selected.status !== 'closed'}
                                    <Button size="sm" variant="subtle" disabled={busy} onclick={() => mutate('dispatch.attach', { id: selected.id, citizenid: officer.citizenid, detach: true })}>Detach</Button>
                                {/if}
                            </div>
                        {:else}<p class="text-sm text-dim">No visible on-duty units attached.</p>{/each}
                    </Card>
                    <RecordTools type="call" id={selected.id} canEdit={can('calls.access')} />
                {/if}
                <Card title="Live map">
                    <p class="text-[13px] text-muted">Schematic map with north at the top. Units refresh every 5 seconds. Only calls on this page appear.</p>
                    {#if mapError}
                        <p role="alert" class="text-sm text-danger">{mapError}</p>
                        <Button size="sm" variant="subtle" onclick={refreshMap}>Retry map</Button>
                    {/if}
                    <div class="map" style:background-image={`url(${mapImage})`} style:aspect-ratio={`${MAP_BOUNDS.maxX - MAP_BOUNDS.minX}/${MAP_BOUNDS.maxY - MAP_BOUNDS.minY}`}>
                        {#each map.units as officer (officer.citizenid)}
                            {#if officer.coords}{@const pos = project(officer.coords.x, officer.coords.y)}
                                <span class="marker unit" style:left={`${pos.x}%`} style:top={`${pos.y}%`} title={`${officer.callsign || officer.name} - ${officer.status}`}></span>
                            {/if}
                        {/each}
                        {#each rows as row (row.id)}
                            {@const pos = project(row.x, row.y)}
                            <button class="marker call" style:left={`${pos.x}%`} style:top={`${pos.y}%`} title={row.title} aria-label={`Open ${row.title}`} onclick={() => select(row.id)}>P{row.priority}</button>
                        {/each}
                    </div>
                    {#if map.units.length === 0}<p class="text-sm text-dim">No visible on-duty units.</p>{/if}
                </Card>
            </div>
        </div>
    {/if}
</div>

<style>
    .map { position: relative; width: 100%; background-size: 100% 100%; overflow: hidden; border-radius: var(--radius-sm) }
    .marker { position: absolute; transform: translate(-50%, -50%); font-size: 13px }
    .unit { width: 8px; height: 8px; border-radius: 999px; background: var(--tone-blue) }
    .call { min-width: 28px; min-height: 28px; border-radius: var(--radius-sm); background: var(--accent); color: white; font-weight: 700 }
    .call:focus-visible { z-index: 1 }
</style>
