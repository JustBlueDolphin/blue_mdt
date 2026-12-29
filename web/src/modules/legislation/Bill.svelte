<script>
    // One bill: its text, its charges, who votes and how, and the step it is at. The server decides every
    // step; the buttons only show what it says this viewer may do.
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { saveEditor } from '$lib/editorLifecycle.js'
    import { dateTime, toLocalInput } from '$lib/format.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Card from '$lib/components/Card.svelte'
    import DocView from '$lib/components/DocView.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import BillCharges from './BillCharges.svelte'
    import BillConflict from './BillConflict.svelte'
    import BillVote from './BillVote.svelte'
    import { formOf } from './draft.js'
    import Badge from '$lib/components/Badge.svelte'
    import { BILL_STATUS, KINDS, fail, fromLocalInput } from './util.js'
    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    let bill = $state(null)
    let error = $state(null)
    let form = $state(null)
    let saved = $state('')
    let newer = $state(null)
    let comparing = $state(false)
    let preview = $state(null)
    let previewVersion = $state(0)
    let request = 0
    let busy = $state(false)
    let effective = $state('')
    let returning = $state(false)
    let reason = $state('')

    function accept(next, edits = null) {
        bill = next
        const baseline = formOf(next)
        saved = JSON.stringify(baseline)
        form = edits ?? baseline
        newer = null
        comparing = false
        setTitle(tab.key, next.title, `${next.id} - ${KINDS[next.kind] ?? next.kind}`)
    }

    async function load(compare = false) {
        const id = params.id, sequence = ++request
        try {
            const next = await call('legislation.bill', { id })
            if (id !== params.id || sequence !== request) return
            error = null
            // A push may have started loading before the first keystroke.
            if (bill?.id === id && (dirty || newer || returning || compare === true)) {
                if (bill.revision !== next.revision || bill.status !== next.status) {
                    newer = next
                    returning = false
                    if (compare === true) comparing = true
                }
                return
            }
            accept(next)
            effective = toLocalInput(Math.floor(Date.now() / 1000) + 300)
        } catch (err) {
            if (id !== params.id || sequence !== request) return
            if (dirty && !['restricted', 'no_access', 'no_permission', 'not_found'].includes(err.code)) return fail(err)
            error = errorText(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => onPush('legislation.changed', (data) => data?.id === params.id && !busy && load()))

    const dirty = $derived(form !== null && JSON.stringify(form) !== saved)
    const editing = $derived(bill?.can.edit === true)
    const canOpen = $derived(preview != null && preview.eligible >= preview.needed)

    const steps = $derived(bill?.review === false ? ['draft', 'vote', 'passed', 'enacted'] : ['draft', 'review', 'vote', 'passed', 'enacted'])
    const stepIndex = $derived(bill ? steps.indexOf(bill.status) : -1)

    function payload() {
        return {
            id: bill.id,
            revision: bill.revision,
            title: form.title,
            charges: form.charges.map((c) => ({ code: c.code, title: c.title, class: c.class, fine: Number(c.fine) || 0, jail: Number(c.jail) || 0, points: Number(c.points) || 0, description: c.description })),
            voters: form.voters.mode === 'role' ? { mode: 'role', role: form.voters.role } : { mode: 'people', people: form.voters.people },
            quorum: Number(form.quorum), majority: Number(form.majority), voteHours: Number(form.voteHours),
        }
    }

    async function handleFailure(err) {
        if (['revision_conflict', 'not_draft', 'bad_status'].includes(err.code)) {
            await load(true)
            if (newer) return
        }
        if (err.code === 'no_voters') previewVersion++
        fail(err)
    }

    async function save(quiet = false) {
        if (busy || newer) return false
        request++
        busy = true
        try {
            const input = payload()
            const sent = JSON.stringify(form)
            const result = await call('legislation.saveBill', input)
            if (input.id !== params.id || input.id !== bill.id) return false
            const edits = sent !== JSON.stringify(form) ? form : null
            accept({ ...bill, ...result.draft, revision: result.revision }, edits)
            if (edits) return false
            if (!quiet) toast('Saved', 'success')
            return true
        } catch (err) {
            await handleFailure(err)
            return false
        } finally {
            busy = false
        }
    }

    const CONFIRM = {
        withdraw: { title: 'Withdraw this bill?', body: 'It leaves the process. It can still be deleted later.', confirm: 'Withdraw', danger: true },
        reject: { title: 'Reject this bill?', body: 'It will not go to the vote.', confirm: 'Reject', danger: true },
        close: { title: 'Close the vote now?', body: 'The votes cast so far decide the bill.', confirm: 'Close vote' },
        enact: { title: 'Enact this bill?', body: 'The law and its charges take effect at the date you chose. This cannot be undone. A later bill can amend or repeal it.', confirm: 'Enact' },
    }

    // The editor sends typing in batches. Drain the final batch before this tab loses
    // write access, including direct-to-vote submission and draft withdrawal.
    async function readyForChange(id, status) {
        if (status === 'draft') {
            try { await saveEditor(tab.key, 'legislation.bill', id) }
            catch {
                toast('Open Bill text and resolve any unsent edits before continuing.', 'error')
                return false
            }
        }
        if (id !== params.id || id !== bill.id || status !== bill.status) {
            toast('The bill changed. Review it before continuing.', 'error')
            return false
        }
        return true
    }

    async function advance(action) {
        if (busy || newer) return
        const current = bill
        const { id, status } = current
        if (CONFIRM[action] && !(await confirm(CONFIRM[action]))) return
        if (bill !== current || newer || busy) return
        if (dirty && !(await save(true))) return
        const revision = bill.revision
        request++
        busy = true
        try {
            if (!await readyForChange(id, status)) return
            const result = await call('legislation.advance', { id, revision, action, effectiveAt: action === 'enact' ? fromLocalInput(effective) : undefined })
            if (action === 'enact' && result?.law) toast(`Enacted as version ${result.version}`, 'success')
            await load()
        } catch (err) {
            await handleFailure(err)
        } finally {
            busy = false
        }
    }

    // Back at City Hall the bill is out of this viewer's sight, so its page closes.
    async function sendBack() {
        busy = true
        try {
            await call('legislation.advance', { id: bill.id, revision: bill.revision, action: 'return', reason })
            toast('Sent back', 'success')
            close(tab.key)
        } catch (err) {
            await handleFailure(err)
        } finally {
            busy = false
        }
    }

    async function vote(choice) {
        if (!(await confirm({ title: choice === 'abstain' ? 'Abstain?' : `Vote ${choice}?`, body: 'Your vote is final.', confirm: choice === 'abstain' ? 'Abstain' : `Vote ${choice}` }))) return
        busy = true
        try {
            await call('legislation.vote', { id: bill.id, choice })
            await load()
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }

    async function remove() {
        if (busy) return
        const { id, status } = bill
        if (!(await confirm({ title: 'Delete this bill?', body: 'The bill, its text and its votes are deleted.', confirm: 'Delete', danger: true }))) return
        busy = true
        try {
            if (!await readyForChange(id, status)) return
            await call('legislation.deleteBill', { id })
            close(tab.key)
        } catch (err) {
            fail(err)
        } finally { busy = false }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
        <Button variant="subtle" class="self-start" onclick={load}>Try again</Button>
    {:else if !bill || !form}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1 basis-80">
                <h1 class="truncate" title={form.title}>{form.title || 'Untitled bill'}</h1>
                <div class="facts">
                    <Badge status={BILL_STATUS[bill.status] ?? { label: bill.status, tone: 'grey' }} />
                    <span>{bill.id}</span>
                    <span>{KINDS[bill.kind] ?? bill.kind}</span>
                    {#if bill.author}<span>Drafted by {bill.author}</span>{/if}
                    {#if bill.status === 'vote' && bill.deadline}<span>Vote closes {dateTime(bill.deadline)}</span>{/if}
                </div>
            </div>
            <div class="flex flex-wrap gap-2" inert={!!newer}>
                {#if bill.can.delete}<Button variant="danger" disabled={busy} onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
                {#if bill.can.withdraw}<Button variant="subtle" disabled={busy} onclick={() => advance('withdraw')}>Withdraw</Button>{/if}
                {#if editing}<Button variant="subtle" disabled={busy || !dirty} onclick={() => save()}>Save</Button>{/if}
                {#if bill.can.submit}
                    <Button disabled={busy || (!bill.review && !canOpen)} onclick={() => advance('submit')}>{bill.review === false ? 'Open vote' : 'Send to review'}</Button>
                {/if}
                {#if bill.can.review}
                    <Button variant="danger" disabled={busy} onclick={() => advance('reject')}>Reject</Button>
                    <Button variant="subtle" disabled={busy} onclick={() => (bill.toJustice ? (returning = true) : advance('return'))}>Return to draft</Button>
                    <Button disabled={busy || !canOpen} onclick={() => advance('approve')}>Open vote</Button>
                {/if}
                {#if bill.can.close}
                    <Button variant={bill.can.vote ? 'subtle' : 'filled'} disabled={busy} onclick={() => advance('close')}>Close vote</Button>
                {/if}
            </div>
        </header>

        {#if newer}
            <div class="notice flex items-center justify-between gap-2" style="--tone: var(--tone-amber)" role="status">
                <span>This bill changed. Your copy is still here.</span>
                <Button size="sm" onclick={() => comparing = true}>Review changes</Button>
            </div>
        {/if}

        {#if bill.status === 'draft' && bill.returnReason}
            <div class="notice max-h-32 overflow-y-auto wrap-anywhere" style="--tone: var(--tone-amber)">
                <strong class="mr-2" style="color: var(--tone-amber)">Sent back by Justice</strong>
                <span class="whitespace-pre-wrap">{bill.returnReason}</span>
            </div>
        {/if}

        <div class="cols" inert={busy && editing}>
            <div>
                {#if bill.can.enact}
                    <Card title="Effective date">
                        <TextField label="Takes effect" type="datetime-local" bind:value={effective} />
                        <p class="text-[13px] text-muted">{bill.kind === 'new' ? 'The new law and its charges take effect on this date.' : 'Until then the current law and charges stay in force.'}</p>
                        <Button size="sm" class="self-start" disabled={busy} onclick={() => advance('enact')}>Sign into law</Button>
                    </Card>
                {/if}
                <Card title="Bill details">
                    {#if editing}<TextField label="Bill title" bind:value={form.title} maxlength={160} />{/if}
                    {#if bill.lawId}
                        <button class="row" onclick={() => open('law', { id: bill.lawId })}>
                            <span class="min-w-0 flex-1">
                                <span class="sub">
                                    <span>{bill.kind === 'repeal' ? 'Repeals' : bill.kind === 'amend' ? 'Amends' : 'Became'}</span>
                                    {#if bill.lawVersion}<span>Version {bill.lawVersion}</span>{/if}
                                </span>
                                <span class="text-sm font-semibold wrap-anywhere">{bill.lawTitle ?? bill.lawId}</span>
                            </span>
                        </button>
                    {/if}
                    <ol class="flex flex-col gap-2" aria-label="Bill progress">
                        {#each stepIndex < 0 ? [bill.status] : steps as step, i (step)}
                            <li class="row text-sm" aria-current={step === bill.status ? 'step' : undefined}>
                                {#if step === bill.status}
                                    <Badge status={BILL_STATUS[step] ?? { label: step, tone: 'grey' }} />
                                    <span class="ml-auto font-semibold">{stepIndex < 0 || step === 'enacted' ? 'Final' : 'Current step'}</span>
                                {:else if i < stepIndex}
                                    <Icon name="check" size={14} /><span>{BILL_STATUS[step].label}</span>
                                {:else}
                                    <span class="text-dim">{BILL_STATUS[step].label}</span>
                                {/if}
                            </li>
                        {/each}
                    </ol>
                </Card>
                <RecordTools type="bill" id={bill.id} bind:tags={bill.tags} canEdit={bill.can.tags} />
                <Backlinks type="bill" id={bill.id} />
            </div>

            <div>
                <Card title={bill.frozen ? 'Text put to the vote' : 'Bill text'} class="fill">
                    {#if editing}
                        <LazyPage load={loadEditor} owner={tab.key} doc="legislation.bill" id={bill.id} minHeight={260} class="flex-1"
                            placeholder="Purpose, definitions and provisions. # links a law, a charge or a record." />
                    {:else if bill.frozen}
                        <DocView class="overflow-y-auto" html={bill.frozenHtml ?? ''} />
                    {:else}
                        {#key bill.revision}
                            <DocView class="overflow-y-auto" doc="legislation.bill" id={bill.id} />
                        {/key}
                    {/if}
                </Card>
            </div>

            <div>
                <BillVote {bill} bind:form bind:preview {previewVersion} {editing} {busy} onvote={vote} onstale={() => load(true)} />
                <BillCharges {bill} bind:form {editing} />
            </div>
        </div>
    {/if}
</div>

{#if newer && comparing && !error}
    {#key newer.revision}
        <BillConflict base={JSON.parse(saved)} mine={form} {newer} onclose={() => comparing = false} onapply={(merged) => accept(newer, merged)} />
    {/key}
{/if}

{#if returning && bill}
    <Modal title="Return to draft" onclose={() => (returning = false)}>
        <TextArea label="What needs changing" bind:value={reason} maxlength={500} rows={4} />
        <p class="text-sm text-muted">The author will be notified. Only their department can see the draft until they submit it again.</p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (returning = false)}>Cancel</Button>
            <Button disabled={busy || !reason.trim()} onclick={sendBack}>Return to draft</Button>
        {/snippet}
    </Modal>
{/if}
