<script>
    import { historyText, historyBuyer } from './history.js'
    import { Button } from '$kit'
    import { call, emitPush, errorText, onPush } from '$lib/api.js'
    import { throttledReload } from '$lib/reload.js'
    import { can, session } from '$lib/session.svelte.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { toastError, confirm } from '$lib/ui.svelte.js'
    import { money } from '$lib/format.js'
    import Card from '$lib/components/Card.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import NewRecord from '../records/NewRecord.svelte'
    import NewBolo from './NewBolo.svelte'
    import StockRegistration from './StockRegistration.svelte'
    import { lookupMessage } from './lookup.js'
    import { status } from './status.js'
    import { vehicleDateTime as dateTime } from './dates.js'
    import RefChip from '$lib/components/RefChip.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import TextField from '$lib/components/TextField.svelte'
    const loadEditor = () => import('$lib/components/editor/Editor.svelte')
    const types = { vehicle: 'Vehicle', weapon: 'Weapon', impound: 'Impound', bolo: 'BOLO' }
    let dialog = $state(null)
    let { tab } = $props()
    const kind = $derived(tab.page)
    const id = $derived(record?.id ?? tab.params?.id)
    let record = $state(null), error = $state(null), loading = $state(true), busy = $state(false), tags = $state([]), title = $state(''), displayed = $state(''), historyPage = $state(1)
    let resolutionReason = $state(''), holdReason = $state('')
    let request = 0, alertRequest = 0
    let alertsUnavailable = $state(false)
    $effect(() => {
        const refresh = throttledReload(refreshBolos, 400)
        const off = onPush('vehicles.changed', (event) => {
            if (event.type === kind && event.id === id) load(true)
            else if (kind === 'vehicle' && event.type === 'bolo') refresh()
            else if (kind === 'impound' && event.type === 'vehicle' && record?.status === 'active' && event.id === record.subject) load(true)
        })
        return () => { off(); refresh.cancel() }
    })
    // BOLO pushes contain no subject. Recheck only the alerts, without opening an audited loan or interrupting a form.
    async function refreshBolos() {
        if (kind !== 'vehicle' || !record || record.stock || record.status === 'scratched' || !can('bolo.view')) return
        const current = ++alertRequest, target = id, generation = session.generation
        try {
            const result = await call('vehicles.vehicle.get', { id: target, summary: true })
            if (current !== alertRequest || target !== record?.id || generation !== session.generation) return
            if (result.status === 'scratched') return load()
            record.bolos = result.bolos ?? []
            alertsUnavailable = false
        } catch (err) {
            if (current !== alertRequest || target !== record?.id || generation !== session.generation) return
            if (['restricted', 'no_permission', 'not_found'].includes(err.code)) return load()
            record.bolos = []
            alertsUnavailable = true
        }
    }
    async function load(refresh = false) {
        const current = ++request
        ++alertRequest
        if (refresh !== true) { loading = true; error = null; record = null }
        try {
            // Once a plate resolves, refresh this VIN. A reassigned plate must not switch an open form to another car.
            const knownId = refresh === true ? id : tab.params?.id
            const plate = kind === 'vehicle' && (!knownId || String(knownId).startsWith('q:')) && tab.params?.plate
            const lookup = !knownId && plate && can('vehicle.create') && typeof plate === 'string' && /^[a-z0-9 ]{1,8}$/i.test(plate.trim())
                ? await call('vehicles.lookup', { query: plate }) : null
            if (current !== request) return
            const result = lookup?.stock ? lookup : lookup?.scratched ? { status: 'scratched', title: 'Scratched VIN', data: {} }
                : await call(`vehicles.${kind}.get`, { id: lookup?.id ?? knownId, plate: lookup?.id ? undefined : plate || undefined, page: historyPage, perPage: 25 })
            if (current !== request) return
            if (result.stock) {
                record = result
                error = dialog = null
                setTitle(tab.key, result.plate, 'Qbox registration')
                return
            }
            if (record && (record.id !== result.id || result.status === 'scratched')) {
                dialog = null
                displayed = holdReason = resolutionReason = ''
            }
            const keepTitle = kind === 'bolo' && result.id === record?.id && result.can?.edit && title !== record.title && !busy
            record = result
            error = null
            alertsUnavailable = false
            tags = result.tags ?? []
            if (!keepTitle) title = result.title
            setTitle(tab.key, result.title, types[kind] + ' • ' + status(result.status)?.label)
        } catch (err) {
            if (current === request) {
                error = kind === 'vehicle' ? lookupMessage(err.code) ?? errorText(err) : errorText(err)
                record = null
                dialog = null
            }
        }
        finally { if (current === request) loading = false }
    }
    $effect(() => {
        tab.params.id
        tab.params.plate
        kind
        session.generation
        dialog = null
        displayed = holdReason = resolutionReason = ''
        historyPage = 1
    })
    $effect(() => { tab.params; kind; session.generation; historyPage; load() })
    const GARAGE_ERRORS = {
        police_hold: 'A police hold is on this vehicle. Lift the hold before releasing it.',
        too_late: 'The hold was too late: the owner had already collected the vehicle.',
        not_staff: 'Only staff at this lot can release the vehicle.',
        not_impounded: 'The garage no longer lists this vehicle as impounded.',
        integration_failed: 'The garage did not confirm the change. Check the vehicle at the lot before retrying.',
        integration_unavailable: 'The garage service is offline. Try again when it is available.',
    }
    const bolo = (next) => action('bolo.save', { title, subjectType: record.data.subjectType, subject: record.subject, plate: record.registration?.plate, status: next })
    async function action(name, payload = {}) {
        if (busy || !record) return
        const target = id, generation = session.generation
        if (!await confirm({ title: name === 'impound.release' ? 'Release and waive fees?' : 'Confirm record change', body: name === 'impound.release' ? 'This staff release returns the vehicle to a garage and waives the quoted fees.' : 'Apply this action to the selected record?', confirm: 'Apply change', danger: name.includes('delete') })) return
        if (busy || target !== id || generation !== session.generation) return
        busy = true
        try {
            await call('vehicles.' + name, { id, ...payload })
            if (generation !== session.generation || target !== id) return
            if (name === 'impound.hold') holdReason = ''
            if (kind === 'impound' && record?.subject) emitPush('vehicles.changed', { type: 'vehicle', id: record.subject })
            if (name.endsWith('delete')) { open(kind + 's'); close(tab.key) }
            else await load(true)
        } catch (err) {
            const garage = name.startsWith('impound.')
            toastError(garage ? GARAGE_ERRORS[err?.code] ?? err : record?.registration ? lookupMessage(err.code) ?? err : err)
            if (name === 'impound.release' && generation === session.generation && target === id) await load(true)
        } finally { busy = false }
    }
</script>

<div class="page">
    {#if loading}<p class="text-sm text-muted" role="status">Loading record…</p>
    {:else if error}<p class="text-sm text-danger" role="alert">{error} <button class="underline" onclick={load}>Retry lookup</button></p>
    {:else if record?.stock}
        <StockRegistration registration={record} />
    {:else if record}
        {@const car = kind === 'vehicle' && record.status !== 'scratched'}
        {@const resolving = ['needs_review', 'pending', 'releasing'].includes(record.status)}
        <header class="card head">
            <div class="min-w-0 flex-1">
                <h1 class="truncate" title={record.title}>{record.title}</h1>
                <div class="facts">
                    <Badge status={status(record.status)} /><Visibility value={record.visibility} />
                    <span>{types[kind]}</span>
                    {#if car && record.data.model}<span>{record.data.model}</span>{/if}
                    {#if record.updated_at}<span>Updated {dateTime(record.updated_at)}</span>{/if}
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                {#if car}
                    {#if record.can?.stolen && record.can?.edit && !record.data.stolen}<Button variant="danger" disabled={busy} onclick={() => action('stolen')}>Report stolen</Button>{/if}
                    {#if record.can?.recovered && record.can?.edit && record.data.stolen}<Button variant="subtle" disabled={busy} onclick={() => action('recovered')}>Mark recovered</Button>{/if}
                    {#if can('bolo.create')}<Button variant="subtle" onclick={() => (dialog = 'bolo')}>New BOLO</Button>{/if}
                    {#if can('reports.create') && can('reports.edit')}<Button onclick={() => (dialog = 'report')}>New report</Button>{/if}
                {:else if kind === 'bolo'}
                    {#if record.can?.delete}<Button variant="danger" disabled={busy} onclick={() => action('bolo.delete')}>Delete BOLO</Button>{/if}
                    {#if record.can?.edit && record.subjectHidden && record.status === 'open'}
                        <Button disabled={busy} onclick={() => action('bolo.close')}>Close BOLO</Button>
                    {:else if record.can?.edit && !record.subjectHidden}
                        <Button disabled={busy || !title.trim()} onclick={() => bolo(record.status === 'open' ? 'closed' : 'open')}>{record.status === 'open' ? 'Close BOLO' : 'Reopen BOLO'}</Button>
                    {/if}
                {:else if kind === 'impound' && record.can?.release && record.can?.edit && record.status === 'active' && !record.policeHold}
                    <Button disabled={busy} onclick={() => action('impound.release')}>Release and waive fees</Button>
                {/if}
            </div>
        </header>

        {#if record.status === 'scratched'}
            <p class="notice" style="--tone: var(--tone-red)">Scratched VIN. Registry identity is withheld.</p>
        {:else}
            {#if car && alertsUnavailable}
                <p class="text-sm text-danger" role="alert">BOLO check unavailable. <button class="underline" onclick={refreshBolos}>Retry</button></p>
            {/if}
            {#if car && (record.data.stolen || record.bolos?.length || record.impound)}
                <section class="notice flex flex-wrap gap-x-6 gap-y-1" style="--tone: var(--tone-red)" aria-label="Alerts">
                    {#if record.data.stolen}<span class="font-semibold">Reported stolen</span>{/if}
                    {#each record.bolos ?? [] as alert (alert.id)}
                        <button class="text-left hover:underline" onclick={() => open('bolo', { id: alert.id })}>BOLO • {alert.title}</button>
                    {/each}
                    {#if record.impound}<span>Impounded at {record.impound.lotLabel || record.impound.lot}{record.impound.policeHold ? ' (police hold)' : ''}</span>{/if}
                </section>
            {:else if kind === 'impound' && resolving}
                <p class="notice" style="--tone: var(--tone-amber)">Garage outcome uncertain. A vehicles manager can reconcile this record after checking the garage.</p>
            {/if}
            <div class="cols">
                <div>
                    {#if car}
                        <Card title="Registration">
                            <dl class="values">
                                <div class="col-span-full"><dt>VIN</dt><dd>{record.data.vin}</dd></div>
                                <div><dt>Registered plate</dt><dd>{record.data.plate}</dd></div>
                                <div><dt>Model</dt><dd>{record.data.model ?? 'Unknown'}</dd></div>
                                <div class="col-span-full"><dt>Owner</dt><dd>{#if record.data.owner}<RefChip type="person" id={record.data.owner} />{:else}{record.data.ownedBy ?? 'Unregistered owner'}{/if}</dd></div>
                                <div><dt>Theft report</dt><dd>{record.data.stolen ? 'Reported stolen' : 'None'}</dd></div>
                                <div><dt>Smog</dt><dd>{record.smog ? record.smog.label + ' (' + record.smog.value + ')' : 'No reading'}</dd></div>
                            </dl>
                            <div data-no-draft><TextField label="Displayed plate" placeholder="Enter the plate you see" maxlength={12} bind:value={displayed} /></div>
                            {#if displayed.trim()}
                                {@const matches = displayed.trim().toUpperCase() === record.data.plate?.trim().toUpperCase()}
                                <Badge status={{ label: matches ? 'Plate matches registration' : 'Plate differs from registration', tone: matches ? 'green' : 'red' }} />
                            {/if}
                        </Card>
                        {#if record.security !== undefined}
                            <Card title="Security">
                                {#if record.security}
                                    <dl class="values">
                                        <div><dt>GPS tracker</dt><dd>{record.security.gps ? 'Fitted' : 'Not fitted'}</dd></div>
                                        <div><dt>Alarm</dt><dd>{({ 1: 'Basic', 2: 'Connected', 3: 'Monitored' })[record.security.alarm] ?? 'Unknown'}</dd></div>
                                        <div><dt>Immobiliser</dt><dd>{({ none: 'None', immobiliser: 'Immobiliser', ghost: 'Ghost immobiliser' })[record.security.immobiliser] ?? 'Unknown'}</dd></div>
                                        <div><dt>Jammer</dt><dd>{record.security.jammedMinutes ? 'Active, ' + record.security.jammedMinutes + ' min left' : 'None active'}</dd></div>
                                    </dl>
                                {:else}<p class="text-sm text-muted">Security status unavailable.</p>{/if}
                            </Card>
                        {/if}
                    {:else if kind === 'bolo'}
                        <Card title="Subject">
                            {#if record.subjectHidden === 'scratched'}<p class="text-sm text-danger">Scratched VIN. Identity withheld.</p>
                            {:else if record.subjectHidden}<p class="text-sm text-muted">Registration unavailable. <button class="underline" onclick={load}>Retry lookup</button></p>
                            {:else}
                                {#if record.registration}
                                    <button class="text-left hover:underline" onclick={() => open('vehicle', { id: record.subject, plate: record.registration.plate })}>{record.registration.plate} · {record.registration.model}</button>
                                {:else}
                                    <div><RefChip type={record.data.subjectType} id={record.subject} /></div>
                                {/if}
                                {#if record.can?.edit}
                                    <TextField label="BOLO title" maxlength={160} bind:value={title} disabled={busy} />
                                    <div><Button size="sm" variant="subtle" disabled={busy || !title.trim() || title === record.title} onclick={() => bolo(record.status)}>Save title</Button></div>
                                {/if}
                            {/if}
                        </Card>
                    {:else if kind === 'impound'}
                        <Card title="Seizure">
                            <div><RefChip type="vehicle" id={record.subject} /></div>
                            <dl class="values">
                                <div><dt>Lot</dt><dd>{record.data.lot}</dd></div>
                                <div><dt>Reason</dt><dd>{record.data.reason || 'None given'}</dd></div>
                                <div><dt>Registered plate</dt><dd>{record.data.registeredPlate || 'Unknown'}</dd></div>
                                <div><dt>Displayed at seizure</dt><dd>{record.data.displayedPlate || 'Unknown'}</dd></div>
                            </dl>
                        </Card>
                    {:else if kind === 'weapon'}
                        <Card title="Registration">
                            <dl class="values">
                                <div><dt>Serial</dt><dd>{record.subject}</dd></div>
                                <div><dt>Model</dt><dd>{record.data.model}</dd></div>
                                <div class="col-span-full"><dt>Registered name</dt><dd>{record.data.registered || 'Not registered'}</dd></div>
                            </dl>
                        </Card>
                    {/if}
                </div>
                <div>
                    {#if car}
                        <Card title="VIN history" count={record.history?.length ?? 0}>
                            {#each [...(record.history ?? [])].reverse() as event}
                                <div class="row">
                                    <div class="min-w-0 flex-1">
                                        <p class="text-sm font-semibold">{historyText(event)}{#if historyBuyer(event)}{' to '}<RefChip type="person" id={historyBuyer(event)} />{/if}</p>
                                        <p class="sub"><span>{dateTime(event.created_unix)}</span>{#if event.actor}<span>By {event.actor}</span>{/if}</p>
                                    </div>
                                </div>
                            {:else}<p class="text-sm text-muted">No registry history.</p>{/each}
                            {#if record.history?.length === 50}<p class="text-[13px] text-muted">Showing the latest 50 events.</p>{/if}
                        </Card>
                    {:else if kind === 'bolo'}
                        <Card title="Notes" class="fill">
                            <LazyPage load={loadEditor} doc="bolo.notes" {id} owner={tab.key} readonly={!record.can?.edit} class="flex-1" />
                        </Card>
                    {:else if kind === 'impound'}
                        <Card title="Collection">
                            {#if record.fees}{@render fees(record.fees)}
                            {:else if record.status === 'active'}<p class="text-sm text-muted">The lot’s charges are unavailable right now.</p>
                            {:else}<Badge status={status(record.status)} />{/if}
                            {#if record.policeHold}<p class="text-sm text-danger">Police hold by {record.policeHold.label} • {record.policeHold.reason}. Lift it on the vehicle page before release.</p>{/if}
                        </Card>
                        {#if record.can?.manage && resolving}
                            <Card title="Reconcile impound">
                                <TextField label="Reconciliation reason" bind:value={resolutionReason} />
                                <div class="flex flex-wrap gap-2">
                                    {#each ['active', 'released', 'failed'] as next}
                                        <Button variant="subtle" disabled={busy || !resolutionReason.trim()} onclick={() => action('impound.resolve', { status: next, reason: resolutionReason })}>Mark {next}</Button>
                                    {/each}
                                </div>
                            </Card>
                        {/if}
                    {:else if kind === 'weapon'}
                        <Card title="Ownership observations">
                            {#each record.history ?? [] as entry}
                                <div class="row">
                                    <div class="min-w-0 flex-1">
                                        <RefChip type="person" id={entry.citizenid} />
                                        <p class="sub"><span>{dateTime(entry.observed_at)}</span><span>{entry.registered || 'Not registered'}</span></p>
                                    </div>
                                </div>
                            {:else}<p class="text-sm text-muted">No observations on this page.</p>{/each}
                            <div class="flex items-center gap-3">
                                <Button variant="subtle" size="sm" disabled={historyPage === 1} onclick={() => historyPage--}>Previous</Button>
                                <span class="text-sm">{historyPage}</span>
                                <Button variant="subtle" size="sm" disabled={(record.history?.length ?? 0) < 25} onclick={() => historyPage++}>Next</Button>
                            </div>
                        </Card>
                    {/if}
                </div>
                <div>
                    {#if car && record.impound}
                        {@const lot = record.impound}
                        <Card title="Impound">
                            <dl class="values">
                                <div><dt>Lot</dt><dd>{lot.lotLabel || lot.lot}</dd></div>
                                <div><dt>Reason</dt><dd>{lot.reason || 'None given'}</dd></div>
                                {#if lot.by}<div class="col-span-full"><dt>Impounded by</dt><dd>{lot.by}</dd></div>{/if}
                            </dl>
                            {@render fees(lot)}
                            {#if lot.policeHold}
                                <p class="text-sm text-danger">Police hold by {lot.policeHold.label} • {lot.policeHold.reason}. Collection and staff release are blocked.</p>
                                {#if record.can?.hold}<Button variant="subtle" disabled={busy} onclick={() => action('impound.hold', { hold: false })}>Lift police hold</Button>{/if}
                            {:else if record.can?.hold}
                                <TextField label="Police hold reason" bind:value={holdReason} />
                                <Button variant="subtle" disabled={busy || !holdReason.trim()} onclick={() => action('impound.hold', { hold: true, reason: holdReason })}>Put on police hold</Button>
                            {/if}
                        </Card>
                    {/if}
                    {#if car && record.finance !== undefined}
                        {@const loan = record.finance}
                        <Card title="Dealership loan">
                            {#if !loan}<p class="text-sm text-muted">Loan status unavailable.</p>
                            {:else if loan.status === 'none'}<p class="text-sm text-muted">No dealership loan.</p>
                            {:else}
                                <Badge status={status(loan.status)} />
                                <dl class="values">
                                    <div><dt>Outstanding</dt><dd>{money(loan.outstanding)}</dd></div>
                                    <div><dt>Total</dt><dd>{money(loan.total)}</dd></div>
                                    <div><dt>Payments made</dt><dd>{loan.paid} × {money(loan.installment)}</dd></div>
                                    {#if loan.nextDue}<div><dt>Next due</dt><dd>{dateTime(loan.nextDue)}</dd></div>{/if}
                                </dl>
                            {/if}
                        </Card>
                    {/if}
                    <RecordTools type={kind} {id} bind:tags canEdit={record.can?.access} />
                    <Backlinks type={kind} {id} />
                </div>
            </div>
        {/if}
    {/if}
</div>

{#snippet fees(data)}
    <dl class="values">
        <div><dt>Lot fee</dt><dd>{money(data.base ?? data.fee)}</dd></div>
        <div><dt>Storage ({data.days} full days)</dt><dd>{money(data.storage)}</dd></div>
        <div><dt>Due to collect</dt><dd>{money(data.total)}</dd></div>
    </dl>
{/snippet}

{#if dialog === 'bolo' && record}
    <NewBolo initial={{ type: 'vehicle', id }} onclose={() => (dialog = null)} oncreated={refreshBolos} />
{:else if dialog === 'report' && record}
    <NewRecord type="report" subject={{ type: 'vehicle', id, plate: record.data.plate }} onclose={() => (dialog = null)} />
{/if}
