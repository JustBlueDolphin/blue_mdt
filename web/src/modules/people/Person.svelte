<script>
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, errorText, onPush, statusText } from './api.js'
    import { setTitle, open } from '$lib/router.svelte.js'
    import { toastError } from '$lib/ui.svelte.js'
    import { money } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { can } from '$lib/session.svelte.js'
    import { medicalRights } from '../medical/index.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import NewRecord from '../records/NewRecord.svelte'
    import NewBolo from '../vehicles/NewBolo.svelte'
    import Alerts from './Alerts.svelte'
    import ChargeForm from './ChargeForm.svelte'
    import History from './History.svelte'
    import Timeline from './Timeline.svelte'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    const sections = [
        ['overview', 'Overview', 'dashboard'],
        ['identity', 'Identity', 'user'],
        ['activity', 'Activity & notes', 'history'],
        ['links', 'Linked records', 'folder'],
    ]
    let focus = $state('overview')
    let profile = $state(null)
    let medical = $state(null)
    let error = $state(null)
    let form = $state(null)
    let refresh = $state(0)
    let registrations = $state(0)
    let reports = $state(0)
    let busy = $state(false)
    let request = 0

    async function load() {
        const token = ++request
        try {
            const next = await call('people.profile', { id: params.id })
            if (token !== request) return
            profile = next
            error = null
            setTitle(tab.key, next.name, `${next.citizenid} - Citizen`)
        } catch (e) {
            if (token === request) {
                profile = null
                error = errorText(e)
            }
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => onPush('people.changed', () => {
        refresh++
        load()
    }))
    $effect(() => onPush('policy.changed', () => {
        refresh++
        registrations++
        load()
    }))
    // Pushes carry record ids, not owner ids. Recheck the permitted links on this
    // profile, keeping unrelated history pages in place when a report changes.
    $effect(() => {
        const updateReports = throttledReload(() => reports++, 300)
        const updateVehicles = throttledReload(() => registrations++, 300)
        const updateAlerts = throttledReload(load, 300)
        const stopReports = onPush('records.changed', ({ type }) => {
            if (type === 'report' && can('reports.view')) updateReports()
        })
        const stopVehicles = onPush('vehicles.changed', ({ type }) => {
            if (type === 'vehicle' && profile?.can.vehicles && can('people.vehicles')) updateVehicles()
            if (type === 'bolo' && can('bolo.view')) updateAlerts()
        })
        return () => {
            stopReports()
            stopVehicles()
            updateReports.cancel()
            updateVehicles.cancel()
            updateAlerts.cancel()
        }
    })

    $effect(() => {
        const id = profile?.citizenid
        medical = null
        if (!id || !medicalRights().profileWarning) return
        let live = true
        call('medical.warning', { id })
            .then((result) => live && (medical = result.warning ?? null))
            .catch((error) => {
                if (live && !['no_permission', 'no_access', 'session_changed'].includes(error?.code)) {
                    medical = 'The medical warning could not be checked.'
                }
            })
        return () => (live = false)
    })

    async function save(name, fields) {
        if (busy || !profile) return false
        busy = true
        try {
            if (await call(name, { id: profile.citizenid, ...fields }) === false) return false
            await load()
            return true
        } catch (e) {
            toastError(e)
            return false
        } finally {
            busy = false
        }
    }

    // How sure the number is, by where the server found it.
    const PHONE = { 'Last used qbx_phone SIM': '(last used)', 'Registered charinfo (possibly outdated)': '(may be old)' }
    const jail = (months) => (months == null ? 'Unknown' : months > 0 ? `${months} months left` : 'Not in prison')
    const facts = $derived(profile ? [
        ['Date of birth', profile.dob],
        ['Gender', profile.gender],
        ['Phone', profile.phone && [profile.phone, PHONE[profile.phone_source]].filter(Boolean).join(' ')],
        ...(profile.can.fingerprints ? [['Fingerprint', profile.fingerprint]] : []),
        ['Job', profile.job],
        ...(profile.custody ? [['Prison time', jail(profile.custody.jailMonths)], ['Ankle monitor', profile.custody.monitor ? 'Fitted' : 'None']] : []),
    ] : [])
    const licences = $derived(profile ? [...new Set([...Object.keys(profile.licenses), ...Object.keys(profile.editable_licenses ?? {})])] : [])
</script>

<div class="page citizen-page">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {:else if !profile}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <Avatar src={profile.photo} name={profile.name} size={54} />
            <div class="min-w-0 flex-1">
                <h1 class="truncate">{profile.name}</h1>
                <div class="facts">
                    <Visibility value={profile.visibility} />
                    <span>{profile.citizenid}</span>
                    {#if profile.job}<span>{profile.job}</span>{/if}
                    {#if profile.phone}<span>{profile.phone}</span>{/if}
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                {#if can('reports.create') && can('reports.edit')}<Button variant="subtle" onclick={() => (form = 'report')}><Icon name="file" size={16} />New report</Button>{/if}
                {#if can('bolo.create')}<Button variant="subtle" onclick={() => (form = 'bolo')}>New BOLO</Button>{/if}
                {#if profile.can.warrant || profile.can.askWarrant}<Button variant="subtle" onclick={() => (form = 'warrant')}>New warrant</Button>{/if}
                {#if !website && profile.can.sentence}<Button onclick={() => (form = 'sentence')}><Icon name="gavel" size={16} />Record sentence</Button>{/if}
            </div>
        </header>

        <Alerts bolos={profile.alerts.bolos} />

        <nav class="file-focus" aria-label="Citizen sections">
            {#each sections as [key, label, icon] (key)}
                <button type="button" aria-pressed={focus === key} onclick={() => (focus = key)}><Icon name={icon} size={16} />{label}</button>
            {/each}
        </nav>

        <div class="cols citizen-sections" data-focus={focus}>
            <div class="citizen-identity">
                <Card title="Identity" class="person-identity">
                    <ImageField label="Mugshot" size={108} purpose="person.mugshot" value={profile.photo} disabled={!profile.can.edit || busy} onchange={(photo) => save('people.photo', { photo: photo ?? '' })} />
                    <dl class="values">
                        {#each facts as [label, value] (label)}<div><dt>{label}</dt><dd>{value ?? 'Unknown'}</dd></div>{/each}
                    </dl>
                </Card>

                {#if medical}
                    <p class="notice" style="--tone: var(--tone-amber)"><b class="mr-1.5 text-[var(--tone)]">Medical</b> {medical}</p>
                {/if}

                {#if profile.can.licensesView}
                    <Card title="Licences" count={licences.filter((l) => profile.licenses[l]).length}>
                        {#each licences as license (license)}
                            <div class="row">
                                <span class="min-w-0 flex-1 text-sm font-semibold capitalize">{license === 'id' ? 'ID' : license}</span>
                                <Badge status={profile.licenses[license] ? { label: 'Valid', tone: 'green' } : { label: 'Not held', tone: 'grey' }} />
                                {#if profile.can.licenses && profile.editable_licenses?.[license]}
                                    <Button size="sm" variant="subtle" disabled={busy} onclick={() => save('people.license', { license, enabled: !profile.licenses[license] })}>{profile.licenses[license] ? 'Revoke' : 'Grant'}</Button>
                                {/if}
                            </div>
                        {:else}<p class="text-sm text-dim">No licences on file.</p>{/each}
                    </Card>
                {/if}

                <RecordTools type="person" id={profile.citizenid} bind:tags={profile.tags} canEdit={profile.can.access} access={profile.can.access} />
            </div>

            <div class="citizen-activity">
                <Timeline id={profile.citizenid} refresh={refresh + registrations + reports} />
                <Card title="Notes" class="fill">
                    <LazyPage load={loadEditor} owner={tab.key} doc="person.notes" id={profile.citizenid} readonly={!profile.can.edit} minHeight={180} class="flex-1" placeholder="What other officers should know. # links records." />
                </Card>
            </div>

            <div class="citizen-links">
                {#if can('warrants.view')}<History id={profile.citizenid} kind="warrant" {refresh} />{/if}
                {#if profile.outstanding?.length}
                    <Card title="Unpaid fines" count={profile.outstanding.length}>
                        {#each profile.outstanding as fine (fine.id)}
                            <button class="row" onclick={() => open('people-sentence', { id: fine.id })}>
                                <span class="min-w-0 flex-1 truncate text-sm font-semibold">{fine.title}</span>
                                <span class="text-[13px] text-muted">{money(fine.fine)}, {statusText(fine.fine_status)}</span>
                            </button>
                        {/each}
                    </Card>
                {/if}
                {#if can('sentences.view')}<History id={profile.citizenid} kind="sentence" {refresh} />{/if}

                {#if profile.can.vehicles && can('people.vehicles')}
                    <DataTable title="Vehicles" perPage={5} key={`${profile.citizenid}:${registrations}`} columns={[{ key: 'plate' }]} load={(p) => call('people.vehicles', { ...p, id: profile.citizenid })} rowKey="vin"
                        onrowclick={can('vehicle.view') ? (row) => open('vehicle', { plate: row.plate }) : null} empty="No registered vehicles.">
                        {#snippet cell(row)}
                            <div class="flex items-center gap-3">
                                <div class="min-w-0 flex-1">
                                    <p class="truncate font-semibold"><span class="capitalize">{row.model ?? 'Vehicle'}</span> {row.plate}</p>
                                    <p class="sub"><span>{row.vin}</span></p>
                                </div>
                                {#if row.status}<span class="text-[13px] text-muted capitalize">{row.status}</span>{/if}
                            </div>
                        {/snippet}
                    </DataTable>
                {/if}

                {#if profile.can.properties && can('people.properties')}
                    <DataTable title="Properties" perPage={5} key={profile.citizenid} columns={[{ key: 'property_name' }]} load={(p) => call('people.properties', { ...p, id: profile.citizenid })} empty="No owned properties.">
                        {#snippet cell(row)}
                            <p class="truncate font-semibold">{row.property_name ?? 'Property'}</p>
                            <p class="sub">
                                <span>Registry #{row.id}</span>
                                <span>Keys:
                                    {#each row.holders as holder, i (holder.citizenid)}{i ? ', ' : ''}<button class="text-text hover:underline" onclick={() => open('person', { id: holder.citizenid })}>{holder.name}</button>{/each}{#if row.hiddenHolders}{row.holders.length ? ', ' : ''}{row.hiddenHolders} restricted{/if}{#if !row.holders.length && !row.hiddenHolders}nobody else{/if}
                                </span>
                            </p>
                        {/snippet}
                    </DataTable>
                {/if}

                {#if profile.loans?.length}
                    <Card title="Defaulted loans" count={profile.loans.length}>
                        {#each profile.loans as loan (loan.id)}
                            <div class="row">
                                <span class="min-w-0 flex-1 truncate text-sm font-semibold">{loan.lender}, loan #{loan.id}</span>
                                <span class="text-[13px] text-muted">{money(loan.owed)} owed</span>
                            </div>
                        {/each}
                    </Card>
                {/if}

                <Backlinks type="person" id={profile.citizenid} />
            </div>
        </div>
    {/if}
</div>

{#if profile && form === 'report'}
    <NewRecord type="report" subject={{ type: 'person', id: profile.citizenid }} onclose={() => (form = null)} />
{:else if profile && form === 'bolo'}
    <NewBolo initial={{ type: 'person', id: profile.citizenid }} onclose={() => (form = null)} oncreated={load} />
{:else if form && profile}<ChargeForm kind={form} person={profile} rights={{ ...profile.can, jail: can('sentences.jail') }} onclose={() => (form = null)}
    onsaved={({ id }) => { const page = `people-${form}`; form = null; refresh++; load(); open(page, { id }) }} />{/if}
