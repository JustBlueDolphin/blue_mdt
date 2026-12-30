<script>
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { ago, dateTime, toLocalInput } from '$lib/format.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { autosave, changed } from '$lib/autosave.js'
    import { recordDetails } from '$lib/details.svelte.js'
    import SaveState from '$lib/components/SaveState.svelte'
    import { can, session } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import { saveEditor } from '$lib/editorLifecycle.js'
    import Location from './Location.svelte'
    import DispatchUpdates from './DispatchUpdates.svelte'
    import VehicleCheck from './VehicleCheck.svelte'
    import CourtLinks from '../courts/CourtLinks.svelte'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import Revisions from '$lib/components/Revisions.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import TemplatePicker from './TemplatePicker.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import ChargesEditor from './ChargesEditor.svelte'
    import Linked from './Linked.svelte'
    import NewRecord from './NewRecord.svelte'
    import PeopleEditor from './PeopleEditor.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { CASE_STATUS, EVIDENCE_STATUS, fromLocalInput, kindOptions, recordError, REPORT_KINDS, REPORT_STATUS, stopOpened, watchRecords } from './common.js'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    let report = $state(null)
    let error = $state(null)
    let reviewing = $state(null)
    let note = $state('')
    let logging = $state(false)
    let bodyHistory = $state(false)
    let narrativeOpen = $state(true)
    let appendNarrative = $state(null)
    const onAppendReady = append => { appendNarrative = append }

    const fail = (err) => toast(recordError(err) ?? errorText(err), 'error')

    const details = recordDetails((id, edits) => {
        if ('when' in edits) {
            edits = { ...edits, occurred: fromLocalInput(edits.when) }
            delete edits.when
        }
        return call('records.reports.update', { id, ...edits })
    }, load, fail)
    const form = $derived(details.state.form)
    let request = 0
    async function load() {
        const ticket = ++request
        try {
            const next = await call('records.reports.get', { id: params.id })
            if (ticket !== request) return
            stopOpened(next.id)
            details.accept(next.id, { title: next.title, kind: next.kind, location: next.location ?? '', when: toLocalInput(next.occurred) }, next.can.edit)
            report = next
            error = null
            setTitle(tab.key, next.title, `#${next.number} - ${REPORT_KINDS[next.kind] ?? next.kind}`)
            return next
        } catch (err) {
            if (ticket === request) error = errorText(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => watchRecords('report', load, () => params.id))
    $effect(() => onPush('people.changed', ({ id }) => {
        if (Object.values(report?.bookings ?? {}).some((b) => b.sentence?.id === id || b.warrant?.id === id)) load()
    }))

    const suspects = $derived(report ? report.people.filter((p) => p.role === 'suspect').map((p) => p.citizenid) : [])

    async function step(name, data = {}) {
        try {
            await call(name, { id: report.id, ...data })
            await load()
            return true
        } catch (err) {
            fail(err)
            return false
        }
    }

    let processing = $state(false)
    let checkingCar = $state(false)
    let locating = $state(false)
    let savingPeople = $state(false)
    let savingCharges = $state(false)
    let pendingLinks = $state(0)
    let savingReport = $state(null)
    const saveBlocked = $derived(!!savingReport || !appendNarrative || checkingCar || locating || savingPeople || savingCharges || pendingLinks > 0)
    let nextReport = $state(null)
    async function addCar() {
        if (checkingCar || !report?.can.edit) return
        const { id, vehiclePlate } = report
        const generation = session.identity
        checkingCar = true
        try {
            if (vehiclePlate && !await confirm({
                title: 'Replace the vehicle on this report?',
                body: `This replaces ${vehiclePlate} with the plate of the car in front of you. The report can hold one vehicle.`,
                confirm: 'Replace vehicle',
            })) return
            if (generation !== session.identity || id !== report?.id || !report.can.edit || vehiclePlate !== report.vehiclePlate) return
            await step('records.reports.front')
        } finally { checkingCar = false }
    }

    // An ordinary save must never undo a colleague's change of status.
    async function saveReport(target = null) {
        const allowed = () => report?.direct && report.can.edit &&
            (!target || (target === 'published' ? report.can.publish : report.can.draft))
        if (saveBlocked || !allowed()) return
        const { id, status } = report
        const generation = session.identity
        const current = () => !error && generation === session.identity && id === report?.id && id === params.id
        savingReport = target ?? 'save'
        try {
            if (!await details.save() || !current()) return
            await saveEditor(tab.key, 'report.body', id)
            if (!current()) return
            if (!allowed() || report.status !== status || changed(form, details.state.saved)) return fail('stale')
            if (target) {
                const result = await call('records.reports.stage', { id, status: target })
                if (!current()) return
                if ((result?.status ?? result) !== target) {
                    fail('stale')
                    await load()
                    return
                }
            }
            const latest = await load()
            if (!latest || !current()) return
            if (latest.status !== (target ?? status)) return fail('stale')
            toast(target === 'published' ? 'Report published' : target === 'draft' ? 'Moved back to draft'
                : status === 'draft' ? 'Draft saved' : 'Changes saved', 'success')
        } catch (err) {
            if (!current()) return
            fail(err)
            if (err?.code === 'bad_status' || err?.code === 'stale') await load()
        } finally { savingReport = null }
    }

    async function submit() {
        if (processing) return
        processing = true
        try {
            if (!await details.save()) return
            await saveEditor(tab.key, 'report.body', report.id)
            if (await step('records.reports.submit')) toast('Submitted for approval', 'success')
        } catch {
            toast('Open Narrative and resolve any unsent edits before submitting.', 'error')
        } finally { processing = false }
    }

    async function review() {
        if (processing) return
        processing = true
        const action = reviewing
        if (await step('records.reports.review', { decision: action, note })) {
            toast(action === 'approve' ? 'Approved' : action === 'return' ? 'Returned to the author' : 'Reopened', 'success')
            reviewing = null
            note = ''
            nextReport = null
            if (action === 'approve') {
                const page = await call('records.reports.list', { status: 'submitted', reviewable: true, perPage: 1 }).catch(() => null)
                nextReport = page?.rows[0] ?? null
            }
        }
        processing = false
    }

    async function remove() {
        if (!(await confirm({ title: `Delete report #${report.number}?`, body: 'The report, its people, charges and links are removed. The audit log keeps a record of the deletion.', confirm: 'Delete', danger: true }))) return
        try {
            await call('records.reports.delete', { id: report.id })
            toast('Report deleted', 'success')
            close(tab.key)
        } catch (err) {
            fail(err)
        }
    }

    async function linkRecord(name, data) {
        pendingLinks++
        try { await step(name, data) }
        finally { pendingLinks-- }
    }
    const linkEvidence = (item, linked = true) => linkRecord('records.evidence.link', { id: item.id, type: 'report', recordId: report.id, linked })
    const linkCase = (item, linked = true) => linkRecord('records.cases.link', { id: item.id, reportId: report.id, linked })
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error} <button class="underline" onclick={load}>Try again</button></p>
    {:else if !report}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        {@const canAddCar = report.can.edit && can('vehicle.view')}
        <header class="card head">
            <div class="min-w-0 flex-1" class:basis-80={report.direct}>
                <h1 class="truncate" title={report.title}>{report.title}</h1>
                <div class="facts">
                    <Badge status={REPORT_STATUS[report.status]} />
                    <Visibility value={report.visibility} />
                    <span>#{report.number}</span>
                    <span>{REPORT_KINDS[report.kind] ?? report.kind}</span>
                    {#if report.department}<span>{report.department.short}</span>{/if}
                    <span>By {report.authorName ?? 'unknown'}, {ago(report.created)}</span>
                    {#if !report.direct && report.reviewedByName && report.status !== 'draft'}<span>{report.status === 'approved' ? 'Approved' : 'Reviewed'} by {report.reviewedByName}</span>{/if}
                </div>
                {#if report.direct && report.can.edit}
                    <p class="mt-1 text-sm text-muted" role="status">
                        {#if !narrativeOpen}Open Narrative to save the report.
                        {:else if !appendNarrative}Waiting for the narrative editor…
                        {:else if report.status === 'draft'}Staff with access can already read this draft. Publish marks it as finished.
                        {:else}This report is finished. You can still edit it. Access stays the same.{/if}
                    </p>
                {/if}
            </div>
            <div class="flex flex-wrap gap-2">
                {#if report.can.delete}<Button variant="danger" disabled={!!savingReport} onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
                {#if report.direct}
                    {#if report.can.edit}
                        {#if report.status === 'published' && report.can.draft}
                            <Button variant="subtle" disabled={saveBlocked} onclick={() => saveReport('draft')}>{savingReport === 'draft' ? 'Reverting…' : 'Revert to draft'}</Button>
                        {/if}
                        <Button variant={report.status === 'draft' && report.can.publish ? 'subtle' : 'filled'} disabled={saveBlocked} onclick={() => saveReport()}>
                            <Icon name="save" size={16} /> {savingReport === 'save' ? 'Saving…' : report.status === 'draft' ? 'Save draft' : 'Save changes'}
                        </Button>
                        {#if report.status === 'draft' && report.can.publish}
                            <Button disabled={saveBlocked} onclick={() => saveReport('published')}><Icon name="check" size={16} /> {savingReport === 'published' ? 'Publishing…' : 'Publish'}</Button>
                        {/if}
                    {/if}
                {:else}
                    {#if report.can.reopen}<Button variant="subtle" onclick={() => (reviewing = 'reopen')}>Reopen</Button>{/if}
                    {#if report.can.return}<Button variant="subtle" onclick={() => (reviewing = 'return')}>Return</Button>{/if}
                    {#if report.can.approve}<Button onclick={() => (reviewing = 'approve')}><Icon name="check" size={16} /> Approve</Button>{/if}
                    {#if report.can.submit}<Button disabled={processing} onclick={submit}><Icon name="check" size={16} /> Submit</Button>{/if}
                {/if}
            </div>
        </header>

        {#if !report.direct && report.status === 'approved' && nextReport}
            <div class="notice flex items-center gap-3" style="--tone: var(--tone-green)">
                <span class="min-w-0 flex-1 truncate">Next for review • #{nextReport.number} {nextReport.title}</span>
                <Button size="sm" variant="subtle" onclick={() => open('report', { id: nextReport.id })}>Review next</Button>
            </div>
        {/if}
        {#if !report.direct && report.status === 'returned' && report.reviewNote}
            <div class="notice flex-none" style="--tone: var(--tone-red)">
                <p class="font-semibold">Returned by {report.reviewedByName ?? 'an approver'}</p>
                <p class="mt-0.5 whitespace-pre-line">{report.reviewNote}</p>
            </div>
        {/if}

        <div class="cols" inert={!!savingReport}>
            <div>
                <Card title="Details">
                    {#snippet actions()}{#if report.can.edit}<SaveState {details} />{/if}{/snippet}
                    {#if !report.direct && report.status === 'approved'}
                        <p class="flex items-center gap-2 text-sm text-muted"><Icon name="lock" size={14} /> Approved and locked{report.can.reopen ? '. Reopen it to change it.' : '.'}</p>
                    {:else if !report.direct && report.status === 'submitted'}
                        <p class="flex items-center gap-2 text-sm text-muted"><Icon name="lock" size={14} /> Locked until it is approved or returned.</p>
                    {/if}
                    <div class="contents" use:autosave={details.save}>
                        <TextField label="Title" bind:value={form.title} maxlength={160} disabled={!report.can.edit} />
                        <div class="grid grid-cols-2 gap-3">
                            <Select label="Type" bind:value={form.kind} options={kindOptions} disabled={!report.can.edit} />
                            <TextField label="Occurred" type="datetime-local" bind:value={form.when} disabled={!report.can.edit} />
                        </div>
                        <Location bind:value={form.location} bind:busy={locating} disabled={!report.can.edit} onlocate={details.save} />
                    </div>
                </Card>

                <Card title="People" count={report.people.length} open={report.can.edit || report.people.length > 0}>
                    <PeopleEditor id={report.id} listVersion={report.listVersion} people={report.people} bind:saving={savingPeople} canEdit={report.can.edit && !savingCharges} onsaved={load} />
                </Card>

                {#if report.callId || report.vehiclePlate || canAddCar}
                    <Card title={report.callId ? 'Call and vehicle' : 'Vehicle'}>
                        {#snippet actions()}
                            {#if canAddCar}<Button size="sm" variant="subtle" disabled={checkingCar} onclick={addCar}>{report.vehiclePlate ? 'Replace with car in front' : 'Add car in front'}</Button>{/if}
                        {/snippet}
                        {#if report.callId && session.me?.dispatch?.reports !== false}
                            <button class="row" onclick={() => open('dispatch-call', { id: report.callId })}>
                                <Icon name="radio" size={16} class="text-dim" />
                                <span class="min-w-0 flex-1 truncate text-sm font-semibold">Call #{report.callId}</span>
                                <span class="text-[13px] text-muted">{report.callCode}</span>
                            </button>
                        {:else if report.callId}
                            <p class="text-sm text-muted">Call #{report.callId} · {report.callCode}</p>
                        {/if}
                        {#if report.vehiclePlate}
                            <VehicleCheck plate={report.vehiclePlate} model={report.vehicleModel} vehicleId={report.vehicleRecord} withheld={report.vehicleWithheld} />
                        {:else if !report.callId}
                            <p class="text-sm text-dim">No vehicle added. Stand behind it and press Add car in front.</p>
                        {/if}
                    </Card>
                {/if}
                {#if report.callId && session.me?.dispatch?.reports !== false}
                    <DispatchUpdates id={report.id} tabKey={tab.key} draft={report.status === 'draft' && report.visibility === 'internal' && report.can.edit} />
                {/if}
            </div>

            <div>
                <Card title="Narrative" class="fill" bind:open={narrativeOpen}>
                    {#snippet actions()}
                        {#if report.can.edit && can('report_templates.view')}<TemplatePicker append={appendNarrative} />{/if}
                        <button class="label px-1 hover:text-text" onclick={() => (bodyHistory = true)}>Text history</button>
                    {/snippet}
                    {#key report.can.edit}
                        <LazyPage load={loadEditor} owner={tab.key} doc="report.body" id={report.id} {onAppendReady} readonly={!report.can.edit} minHeight={220} class="flex-1"
                            placeholder="What happened, in order. @ names a person, # links a record." />
                    {/key}
                </Card>
            </div>

            <div>
                <Card title="Charges" count={report.charges.length} open={report.can.edit || report.charges.length > 0}>
                    <ChargesEditor id={report.id} listVersion={report.listVersion} bookings={report.bookings} {suspects} charges={report.charges} bind:saving={savingCharges} canEdit={report.can.edit && !savingPeople} penalCode={report.penalCode} onsaved={load} />
                </Card>

                <Card title="Evidence" count={report.evidence.length} open={report.can.edit || report.evidence.length > 0}>
                    {#snippet actions()}
                        {#if report.can.edit && can('evidence.create')}<Button size="sm" variant="subtle" onclick={() => (logging = true)}><Icon name="plus" size={13} /> Log new</Button>{/if}
                    {/snippet}
                    <Linked type="evidence" items={report.evidence} statuses={EVIDENCE_STATUS} canAdd={report.can.edit && can('evidence.view')} canRemove={report.can.edit}
                        onadd={(v) => linkEvidence(v)} onremove={(item) => linkEvidence(item, false)} empty="No evidence linked." />
                </Card>

                <Card title="Cases" count={report.cases.length} open={can('cases.edit') || report.cases.length > 0}>
                    <Linked type="case" items={report.cases} statuses={CASE_STATUS} canAdd={can('cases.edit')} canRemove={can('cases.edit')}
                        onadd={(v) => linkCase(v)} onremove={(item) => linkCase(item, false)} empty="Not part of a case." />
                </Card>

                {#if can('court.view')}<CourtLinks type="report" record={report} />{/if}
                <RecordTools type="report" id={report.id} bind:tags={report.tags} canEdit={report.can.tags} />
                <Backlinks type="report" id={report.id} />
            </div>
        </div>
    {/if}
</div>

{#if reviewing && report && !report.direct}
    <Modal title={reviewing === 'approve' ? 'Approve report' : reviewing === 'return' ? 'Return report' : 'Reopen report'} onclose={() => (reviewing = null)}>
        <p class="text-sm text-muted">
            {#if reviewing === 'approve'}The report is locked once approved.{:else if reviewing === 'return'}The author is notified and can change and resubmit it.{:else}The report goes back to draft.{/if}
        </p>
        <TextArea label={reviewing === 'return' ? 'What needs changing' : 'Note (optional)'} bind:value={note} maxlength={500} rows={4} />
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (reviewing = null)}>Cancel</Button>
            <Button disabled={processing || (reviewing === 'return' && !note.trim())} onclick={review}>{reviewing === 'approve' ? 'Approve' : reviewing === 'return' ? 'Return' : 'Reopen'}</Button>
        {/snippet}
    </Modal>
{/if}
{#if logging && report}<NewRecord type="evidence" link={{ type: 'report', id: report.id }} onclose={() => (logging = false)} oncreated={load} />{/if}
{#if bodyHistory && report}<Revisions type="report.body" id={report.id} onclose={() => (bodyHistory = false)} />{/if}
