<script>
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { autosave } from '$lib/autosave.js'
    import { recordDetails } from '$lib/details.svelte.js'
    import { saveEditor } from '$lib/editorLifecycle.js'
    import { ago, dateTime } from '$lib/format.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import SaveState from '$lib/components/SaveState.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import Attachments from './Attachments.svelte'
    import Discovery from './Discovery.svelte'
    import FileDoc from './FileDoc.svelte'
    import Parties from './Parties.svelte'
    import Schedule from './Schedule.svelte'
    import SentenceAction from './SentenceAction.svelte'
    import { DOC_STATUS, HEARING_STATUS, RULED, fail, hearingKind, kindLabel } from './util.js'
    const loadEditor = () => import('$lib/components/editor/Editor.svelte')
    let { params = {}, tab } = $props()

    let doc = $state(null), error = $state(null), busy = $state(false)
    let filing = $state(false), scheduling = $state(false), asking = $state(null)
    let decision = $state(null), note = $state('')
    let request = 0
    const editing = $derived(doc?.can.edit === true)
    const draft = $derived(doc?.status === 'draft')
    let statusChoice = $derived(doc?.status)
    const details = recordDetails(async (id, edits) => {
        const payload = { id, ...edits }
        if (edits.parties) payload.parties = edits.parties.map(({ citizenid, role }) => ({ citizenid, role }))
        if (edits.links) payload.links = edits.links.map(({ type, id }) => ({ type, id }))
        if ('warrant' in edits) {
            payload.warrantId = edits.warrant?.id ?? ''
            delete payload.warrant
        }
        const result = await call('courts.updateDoc', payload)
        if (result === false) throw new Error('Could not save the filing. Try again.')
        if (result.aclSkipped) toast('Saved. New parties need an access grant to read this document.', 'info')
    }, load, fail)
    const form = $derived(details.state.form)
    const statuses = $derived(Object.entries(DOC_STATUS)
        .filter(([value]) => value === doc?.status || (!['granted', 'denied'].includes(value) &&
            (value !== 'draft' || doc?.visibility !== 'public') &&
            (doc?.can.rule || (value !== 'draft' && !RULED.includes(value) && !RULED.includes(doc?.status)))))
        .map(([value, s]) => ({ value, label: s.label })))

    async function load() {
        const ticket = ++request
        try {
            const d = await call('courts.doc', { id: params.id })
            if (ticket !== request) return
            details.accept(d.id, {
                title: d.title, caseNo: d.caseNo ?? '',
                parties: d.parties.map(({ citizenid, role, name }) => ({ citizenid, role, name })),
                links: d.links.map(({ type, id }) => ({ type, id })),
                attachments: d.attachments.map((a) => ({ url: a.url, label: a.label ?? '' })),
                warrant: d.warrantId ? { type: 'warrant', id: d.warrantId } : null,
            }, d.can.edit)
            doc = d
            error = null
            setTitle(tab.key, d.title, d.id + ' • ' + kindLabel(d.kind))
        } catch (err) {
            if (ticket === request) error = errorText(err)
        }
    }

    $effect(() => { params.id; load() })
    $effect(() => onPush('courts.changed', (data) => {
        if (data?.id === params.id || doc?.related.some((row) => row.id === data?.id)) load()
    }))
    $effect(() => onPush('hearings.changed', () => load()))
    $effect(() => onPush('policy.changed', (data) => {
        if (data?.record?.type === 'court_doc' && data.record.id === params.id) load()
    }))

    async function transition(status, ruling = false) {
        if (busy || !status || status === doc.status) return
        const previous = doc.status
        busy = true
        try {
            if (!ruling) {
                const action = draft ? (doc.judicial ? 'Issue' : 'File') : DOC_STATUS[status].label
                if (!await confirm({ title: draft ? action + ' this document?' : 'Change status to ' + action.toLowerCase() + '?',
                    body: draft ? 'The parties will be notified. Only a judge can edit the text after filing.' : 'The parties will be notified of this change.',
                    confirm: draft ? action : 'Change status' })) return
            }
            if (!await details.save()) return
            try { if (doc.can.text) await saveEditor(tab.key, 'courts.body', doc.id) }
            catch { return toast('Open Document and resolve any unsent edits before continuing.', 'error') }
            if (previous !== doc.status) return toast('The status changed. Check the document again.', 'error')
            if (ruling) await call('courts.decide', { id: doc.id, decision: status, note: note.trim() })
            else await call('courts.updateDoc', { id: doc.id, status, expectedStatus: previous })
            decision = null
            note = ''
            toast(DOC_STATUS[status].label, 'success')
            await load()
        } catch (err) { fail(err) }
        finally { statusChoice = doc.status; busy = false }
    }

    async function remove() {
        if (busy || !(await confirm({ title: 'Delete this document?', body: 'The document, its parties and its discovery requests are deleted.', confirm: 'Delete', danger: true }))) return
        busy = true
        try {
            await call('courts.deleteDoc', { id: doc.id })
            close(tab.key)
        } catch (err) { fail(err) }
        finally { busy = false }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error} <button class="underline" onclick={load}>Try again</button></p>
    {:else if !doc}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1 basis-80">
                <h1 class="truncate" title={doc.title}>{doc.title}</h1>
                <div class="facts">
                    <Badge status={DOC_STATUS[doc.status]} /><Visibility value={doc.visibility} />
                    <span>{kindLabel(doc.kind)}</span><span>{doc.id}</span>
                    {#if doc.caseNo}<span>{doc.caseNo}</span>{/if}
                    {#if doc.filedBy}<span>By {doc.filedBy}, {ago(doc.createdAt)}</span>{/if}
                    {#if doc.parentId}<RefChip type="court_doc" id={doc.parentId} />{/if}
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                {#if doc.can.delete}<Button variant="danger" disabled={busy} onclick={remove}>Delete</Button>{/if}
                {#if doc.can.schedule}<Button variant="subtle" disabled={busy} onclick={async () => { if (await details.save()) scheduling = true }}>Schedule hearing</Button>{/if}
                {#if doc.can.file}<Button variant="subtle" disabled={busy} onclick={async () => { if (await details.save()) filing = true }}>File in this case</Button>{/if}
                {#if draft && editing}
                    <Button disabled={busy || doc.visibility === 'public'} onclick={() => transition(doc.judicial ? 'issued' : 'filed')}>{doc.judicial ? 'Issue' : 'File with the court'}</Button>
                {:else if doc.can.grant}
                    <Button variant="danger" disabled={busy} onclick={() => { note = ''; decision = 'denied' }}>Deny</Button>
                    <Button disabled={busy} onclick={() => { note = ''; decision = 'granted' }}>Grant</Button>
                {/if}
            </div>
        </header>
        {#if draft && doc.visibility === 'public'}
            <p class="notice" style="--tone: var(--tone-amber)">This older draft is hidden from the portal. Change Public to another visibility in Access before filing.</p>
        {:else if draft}
            <p class="notice" style="--tone: var(--tone-blue)">Draft • Parties are notified when this is filed.</p>
        {:else if doc.can.grant}
            <p class="notice" style="--tone: var(--tone-amber)">Awaiting your ruling</p>
        {:else if doc.decision && ['granted', 'denied'].includes(doc.status)}
            <div class="notice" style="--tone: var(--tone-{DOC_STATUS[doc.status].tone})">
                <p class="font-semibold">{DOC_STATUS[doc.status].label} by {doc.decision.by}, {dateTime(doc.decision.at)}</p>
                {#if doc.decision.note}<p class="whitespace-pre-line break-words">{doc.decision.note}</p>{/if}
            </div>
        {/if}
        <div class="cols">
            <div>
                <Card title="Details">
                    {#snippet actions()}{#if editing}<SaveState {details} />{/if}{/snippet}
                    <div class="contents" use:autosave={details.save}>
                        <TextField label="Title" bind:value={form.title} maxlength={160} disabled={!editing} />
                        <TextField label="Case number" bind:value={form.caseNo} maxlength={32} disabled={!editing} />
                    </div>
                    {#if editing && !draft && statuses.length > 1}
                        <div data-no-draft>
                            <Select label="Status" bind:value={statusChoice} options={statuses} disabled={busy} onchange={(value) => transition(value)} />
                            {#if doc.visibility === 'public' && doc.can.rule}
                                <p class="text-sm text-muted">To return to Draft, change Public to another visibility in Access first.</p>
                            {/if}
                        </div>
                    {/if}
                </Card>
                <Card title="Parties" count={form.parties.length}>
                    <Parties bind:parties={form.parties} {editing} onchange={details.save}>
                        {#snippet actions(person)}
                            {#if !draft}<SentenceAction {person} {doc} onlinked={load} />{/if}
                        {/snippet}
                    </Parties>
                </Card>
                <Card title="Attachments" count={form.attachments.length} open={editing || form.attachments.length > 0}>
                    <Attachments bind:attachments={form.attachments} {editing} onchange={details.save} />
                </Card>
            </div>
            <div>
                <Card title="Document" class="fill">
                    {#key doc.can.text}
                        <LazyPage load={loadEditor} owner={tab.key} doc="courts.body" id={doc.id} readonly={!doc.can.text} minHeight={220} class="flex-1"
                            placeholder="Facts, grounds and relief sought. @ names a person, # links a record, law or charge." />
                    {/key}
                </Card>
            </div>
            <div>
                <Card title="Linked records" count={form.links.length + (doc.kind === 'warrant' && form.warrant &&
                    !form.links.some(link => link.type === 'warrant' && String(link.id) === String(form.warrant.id)) ? 1 : 0)}>
                    {#if doc.kind === 'warrant'}
                        {#if editing && session.recordTypes.some((t) => t.name === 'warrant')}
                            <RecordPicker types={['warrant']} label="Warrant record" bind:value={form.warrant} onchange={details.save} />
                        {:else if form.warrant}<RefChip type="warrant" id={form.warrant.id} />{/if}
                    {/if}
                    {#if editing}
                        <RecordPicker multiple bind:value={form.links} placeholder="Reports, cases, evidence, laws…" onchange={details.save} />
                        {#if form.links.length > 20}<p class="text-sm text-danger">Keep up to 20 linked records.</p>{/if}
                    {:else if form.links.length}
                        {#each form.links as l (l.type + l.id)}<div class="row"><RefChip type={l.type} id={l.id} /></div>{/each}
                    {:else if doc.kind !== 'warrant' || !form.warrant}
                        <p class="text-sm text-dim">No linked records.</p>
                    {/if}
                </Card>
                <Card title="Hearings" count={doc.hearings.length} open={doc.hearings.length > 0}>
                    {#each doc.hearings as h (h.id)}
                        <button class="row" onclick={() => open('hearing', { id: h.id })}>
                            <span class="min-w-0 flex-1"><span class="text-sm font-semibold">{hearingKind(h.kind)}</span>
                                <span class="sub"><span>{dateTime(h.startsAt)}</span>{#if h.courtroom}<span>{h.courtroom}</span>{/if}</span></span>
                            <Badge status={HEARING_STATUS[h.status]} />
                        </button>
                    {:else}<p class="text-sm text-dim">None scheduled.</p>{/each}
                </Card>
                <Card title="In this case" count={doc.related.length} open={doc.related.length > 0}>
                    {#each doc.related as r (r.id)}
                        <button class="row" onclick={() => open('court-doc', { id: r.id })}>
                            <span class="min-w-0 flex-1"><span class="text-sm font-semibold">{r.title}</span><span class="sub">{kindLabel(r.kind)}</span></span>
                            <Badge status={DOC_STATUS[r.status]} />
                        </button>
                    {:else}<p class="text-sm text-dim">No other visible documents.</p>{/each}
                </Card>
                <Discovery {doc} bind:asking bind:busy onchange={load} />
                <RecordTools type="court_doc" id={doc.id} bind:tags={doc.tags} canEdit={doc.can.tags} />
                <Backlinks type="court_doc" id={doc.id} />
            </div>
        </div>
    {/if}
</div>
{#if filing}<FileDoc parent={doc} onclose={(id) => { filing = false; if (id) load() }} />{/if}
{#if scheduling}<Schedule {doc} onclose={() => (scheduling = false)} />{/if}
{#if decision}
    <Modal title={decision === 'denied' ? 'Deny filing' : 'Grant filing'} onclose={() => { if (!busy) decision = null }}>
        <p class="text-sm text-muted">{doc.title} • {doc.id}</p>
        <TextArea label={decision === 'denied' ? 'Reason for denial' : 'Ruling note (optional)'} bind:value={note} maxlength={500} rows={4} />
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => (decision = null)}>Cancel</Button>
            <Button variant={decision === 'denied' ? 'danger' : 'filled'} disabled={busy || !doc.can.grant || (decision === 'denied' && !note.trim())} onclick={() => transition(decision, true)}>
                {decision === 'denied' ? 'Deny filing' : 'Grant filing'}
            </Button>
        {/snippet}
    </Modal>
{/if}
