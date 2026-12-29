<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { close, setTitle } from '$lib/router.svelte.js'
    import { autosave } from '$lib/autosave.js'
    import { recordDetails } from '$lib/details.svelte.js'
    import SaveState from '$lib/components/SaveState.svelte'
    import { can } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import CourtLinks from '../courts/CourtLinks.svelte'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import Revisions from '$lib/components/Revisions.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Gallery from './Gallery.svelte'
    import Linked from './Linked.svelte'
    import NewRecord from './NewRecord.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { CASE_STATUS, EVIDENCE_STATUS, PRIORITY, recordError, REPORT_STATUS, statusOptions, watchRecords } from './common.js'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    let item = $state(null)
    let error = $state(null)
    let picked = $state(null)
    let logging = $state(false)
    let summaryHistory = $state(false)
    let busy = $state(false)

    const fail = (err) => toast(recordError(err) ?? errorText(err), 'error')

    const details = recordDetails((id, edits) => {
        return call('records.cases.update', { id, ...edits })
    }, load, fail)
    const form = $derived(details.state.form)
    let request = 0
    async function load(checkAttachment = false) {
        const ticket = ++request
        try {
            const next = await call('records.cases.get', { id: params.id })
            if (ticket !== request) return
            details.accept(next.id, { title: next.title, status: next.status, priority: next.priority }, next.can.edit)
            item = next
            error = null
            setTitle(tab.key, next.title, `#${next.number} - Case`)
            return next
        } catch (err) {
            if (checkAttachment === true) throw err
            if (ticket === request) error = errorText(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => watchRecords('case', load, () => params.id))

    async function run(name, data) {
        busy = true
        try {
            const result = await call(name, { id: item.id, ...data })
            if (result === false) return false
            await load()
            return result ?? true
        } catch (err) {
            fail(err)
            return false
        } finally {
            busy = false
        }
    }

    const officers = (list) => list.map((o) => ({ citizenid: o.citizenid, role: o.role }))
    function addOfficer(value) {
        picked = null
        if (!value || item.officers.some((o) => o.citizenid === value.id)) return
        run('records.cases.officers', { officers: [...officers(item.officers), { citizenid: value.id, role: item.officers.length ? 'assigned' : 'lead' }] })
    }
    const removeOfficer = (cid) => run('records.cases.officers', { officers: officers(item.officers.filter((o) => o.citizenid !== cid)) })
    const makeLead = (cid) => run('records.cases.officers', { officers: item.officers.map((o) => ({ citizenid: o.citizenid, role: o.citizenid === cid ? 'lead' : 'assigned' })) })

    const linkReport = (report, linked = true) => run('records.cases.link', { reportId: report.id, linked })
    const linkEvidence = (evidence, linked = true) =>
        call('records.evidence.link', { id: evidence.id, type: 'case', recordId: item.id, linked }).then(load).catch(fail)

    async function remove() {
        if (!(await confirm({ title: `Delete case #${item.number}?`, body: 'The case is removed. Its reports and evidence stay; only the links go.', confirm: 'Delete', danger: true }))) return
        try {
            await call('records.cases.delete', { id: item.id })
            toast('Case deleted', 'success')
            close(tab.key)
        } catch (err) {
            fail(err)
        }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error} <button class="underline" onclick={load}>Try again</button></p>
    {:else if !item}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1">
                <h1 class="truncate" title={item.title}>{item.title}</h1>
                <div class="facts">
                    <Badge status={CASE_STATUS[item.status]} />
                    <Badge status={PRIORITY[item.priority]} />
                    <Visibility value={item.visibility} />
                    <span>Case #{item.number}</span>
                    <Dept of={item.department} />
                    <span>Opened by {item.authorName ?? 'unknown'}, {ago(item.created)}</span>
                </div>
            </div>
            {#if item.can.delete}<Button variant="danger" onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
        </header>

        <div class="cols">
            <div>
                <Card title="Details">
                    {#snippet actions()}{#if item.can.edit}<SaveState {details} />{/if}{/snippet}
                    <div class="contents" use:autosave={details.save}>
                        <TextField label="Title" bind:value={form.title} maxlength={160} disabled={!item.can.edit} />
                        <div class="grid grid-cols-2 gap-3">
                            <Select label="Status" bind:value={form.status} options={statusOptions(CASE_STATUS)} disabled={!item.can.edit || busy} />
                            <Select label="Priority" bind:value={form.priority} options={statusOptions(PRIORITY)} disabled={!item.can.edit || busy} />
                        </div>
                    </div>
                </Card>

                <Card title="Officers" count={item.officers.length}>
                    {#each item.officers as officer (officer.citizenid)}
                        <div class="row">
                            <span class="min-w-0 flex-1"><RefChip type="officer" id={officer.citizenid} /></span>
                            {#if officer.role === 'lead'}
                                <span class="text-[13px] font-semibold text-accent-light">Lead</span>
                            {:else if item.can.edit}
                                <button class="label hover:text-text" disabled={busy} onclick={() => makeLead(officer.citizenid)}>Make lead</button>
                            {/if}
                            {#if item.can.edit}
                                <button class="text-dim hover:text-danger" aria-label="Remove officer" disabled={busy} onclick={() => removeOfficer(officer.citizenid)}><Icon name="x" size={13} /></button>
                            {/if}
                        </div>
                    {:else}
                        <p class="text-sm text-dim">Nobody assigned.</p>
                    {/each}
                    {#if item.can.edit}<RecordPicker types={['officer']} bind:value={picked} placeholder="Assign an officer…" onchange={addOfficer} />{/if}
                </Card>

                {#if item.people?.length}
                    <Card title="People on reports" count={item.people.length}>
                        {#each item.people as person (person.citizenid + person.role)}
                            <div class="row"><span class="min-w-0 flex-1"><RefChip type="person" id={person.citizenid} /></span>
                                <span class="text-[13px] text-muted">{person.role}</span></div>
                        {/each}
                    </Card>
                {/if}

                <Card title="Attachments" count={item.attachments.length} open={item.can.edit || item.attachments.length > 0}>
                    <Gallery items={item.attachments} purpose="case.attachment" canEdit={item.can.edit} empty="No attachments."
                        refresh={async () => (await load(true))?.attachments}
                        onadd={(url) => run('records.cases.attach', { url })} onremove={(a) => run('records.cases.detach', { attachment: a.id })} />
                </Card>
            </div>

            <div>
                <Card title="Summary" class="fill">
                    {#snippet actions()}
                        <button class="label px-1 hover:text-text" onclick={() => (summaryHistory = true)}>Text history</button>
                    {/snippet}
                    <LazyPage load={loadEditor} owner={tab.key} doc="case.summary" id={item.id} minHeight={220} class="flex-1"
                        placeholder="Theory of the case, leads, next steps. # links reports, evidence and vehicles." />
                </Card>
            </div>

            <div>
                <Card title="Reports" count={item.reports.length}>
                    <Linked type="report" items={item.reports} statuses={REPORT_STATUS} canAdd={item.can.edit && can('reports.view')} canRemove={item.can.edit}
                        onadd={(v) => linkReport(v)} onremove={(r) => linkReport(r, false)} empty="No reports in this case yet." />
                </Card>

                <Card title="Evidence" count={item.evidence.length}>
                    {#snippet actions()}
                        {#if item.can.edit && can('evidence.create')}<Button size="sm" variant="subtle" onclick={() => (logging = true)}><Icon name="plus" size={13} /> Log new</Button>{/if}
                    {/snippet}
                    <Linked type="evidence" items={item.evidence} statuses={EVIDENCE_STATUS} canAdd={item.can.edit && can('evidence.view')} canRemove={item.can.edit}
                        onadd={(v) => linkEvidence(v)} onremove={(e) => linkEvidence(e, false)} empty="No evidence linked." />
                </Card>

                {#if can('court.view')}<CourtLinks type="case" record={item} />{/if}
                <RecordTools type="case" id={item.id} bind:tags={item.tags} canEdit={item.can.tags} />
                <Backlinks type="case" id={item.id} />
            </div>
        </div>
    {/if}
</div>

{#if logging && item}<NewRecord type="evidence" link={{ type: 'case', id: item.id }} onclose={() => (logging = false)} oncreated={load} />{/if}
{#if summaryHistory && item}<Revisions type="case.summary" id={item.id} onclose={() => (summaryHistory = false)} />{/if}
