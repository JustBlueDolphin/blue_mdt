<script>
    // One warrant or one sentence.
    import { Button } from '$kit'
    import { call, errorText, fineDestination, onPush, orderErrors, statusText, WARRANT_STATUS } from './api.js'
    import { arrestOnWarrant } from './arrest.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { confirm, toastError, toast } from '$lib/ui.svelte.js'
    import { dateTime, money } from '$lib/format.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import SentenceOutcome from './SentenceOutcome.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Visibility from '$lib/components/Visibility.svelte'

    let { params = {}, tab, kind } = $props()

    let record = $state(null)
    let error = $state(null)
    let busy = $state(false)
    let jailReason = $state('')
    let jailVerified = $state(false)
    let reviewReason = $state('')
    let writing = $state(null)
    let words = $state('')
    let request = 0

    async function load() {
        const token = ++request
        try {
            const next = await call('people.record', { id: params.id, kind })
            if (token !== request) return
            if (writing === 'expunge' && (!next.canExpunge || next.expungeBlocked
                || record?.id !== next.id || record?.expunge_version !== next.expunge_version)) {
                writing = null
                words = ''
                if (!busy) toast('The sentence changed. Review it before issuing an order.')
            }
            if (record?.id !== next.id || record?.jail_status !== next.jail_status) {
                jailReason = ''
                jailVerified = false
            }
            record = next
            error = null
            setTitle(tab.key, next.title, kind === 'sentence' ? 'Sentence' : next.scope ? 'Search warrant' : 'Arrest warrant')
        } catch (e) {
            if (token === request) {
                record = null
                writing = null
                words = jailReason = reviewReason = ''
                setTitle(tab.key, kind === 'sentence' ? 'Sentence' : 'Warrant')
                error = errorText(e)
            }
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => onPush('people.changed', ({ id }) => {
        if (id === params.id) load()
    }))
    $effect(() => onPush('policy.changed', load))

    async function run(work) {
        if (busy) return
        const generation = session.generation
        busy = true
        try {
            await work()
            return generation === session.generation
        } catch (e) {
            if (generation === session.generation) toastError(e)
        } finally {
            if (generation === session.generation) await load()
            busy = false
        }
    }

    async function resetJail(choice) {
        const id = record.id, expectedStatus = record.jail_status
        const verified = jailVerified, reason = jailReason.trim()
        const retry = choice === 'allow_retry'
        if (!(await confirm(retry
            ? { title: 'Allow another jail application?', body: 'Only continue if the prison confirmed that this term was never added. An officer must still use Apply jail in person.', confirm: 'Allow retry' }
            : { title: 'Mark jail time set?', body: 'This prevents applying this sentence again. It does not change the prison term or move the citizen.', confirm: 'Mark time set' }))) return
        if (record?.id !== id || record.jail_status !== expectedStatus) return toast('Custody status changed. Review the receipt again.', 'error')
        await run(async () => {
            await call('people.resetJail', { id, reason, expectedStatus, choice, verified })
            jailReason = ''
            jailVerified = false
        })
    }

    async function review(status) {
        if (!(await confirm({ title: 'Resolve uncertain fine?', body: 'Verify the payment evidence first. This records your decision without debiting the citizen. Confirming payment also attempts a pending account deposit.', confirm: 'Record decision' }))) return
        await run(async () => {
            await call('people.reviewFine', { id: record.id, status, reason: reviewReason })
            reviewReason = ''
        })
    }

    const REASONS = {
        person_offline: 'Citizen is offline. The fine remains outstanding.',
        insufficient_funds: 'Insufficient bank funds. The fine remains outstanding.',
        jail_limit: 'The remaining term could not be verified or the total exceeds the prison limit.',
        jail_review: 'Check the prison record and resolve the failed application on this receipt.',
        too_far: 'Move closer to the citizen (within 15 m) to apply jail time.',
    }
    const act = (name) => run(async () => {
        const result = await call(name, { id: record.id })
        if (result?.reason) toast(REASONS[result.reason] ?? 'Payment was refused. The fine remains outstanding.')
    })

    // What each step of a warrant asks first.
    const STEPS = {
        served: () => ({ title: 'Mark this warrant served?', body: record.scope ? 'The search is done. It cannot be used again.' : 'The citizen is no longer wanted on it.', confirm: 'Mark served' }),
        expired: () => ({ title: 'Confirm that it expired?', body: 'It was not served in time.', confirm: 'Confirm expiry' }),
        closed: () => ({ title: 'Close this warrant?', body: 'It is no longer valid. To act on it a new one is needed.', confirm: 'Close warrant', danger: true }),
        withdrawn: () => ({ title: 'Withdraw this request?', body: 'No judge will decide on it, until you ask again.', confirm: 'Withdraw' }),
    }
    async function resolve(status) {
        if (await confirm(STEPS[status]())) await run(() => call('people.resolveWarrant', { id: record.id, status }))
    }

    async function sign() {
        if (await confirm({ title: 'Sign this warrant?', body: `Officers can act on it at once. It is valid for ${record.hours} hours from now.`, confirm: 'Sign warrant' }))
            if (await run(() => call('people.decideWarrant', { id: record.id, sign: true }))) toast('Signed. The officer was told.', 'success')
    }

    function write(what) {
        words = what === 'ask' ? (record.reason ?? '') : ''
        writing = what
    }
    async function send() {
        if (writing === 'expunge') {
            const { id, citizenid, expunge_version: version } = record
            if (await run(() => call('people.expunge', { id, version, reason: words }))) {
                toast('Sentence expunged. The court order was recorded.', 'success')
                if (open('person', { id: citizenid })) await close(tab.key)
            }
            return
        }
        const refuse = writing === 'refuse'
        if (!(await run(() => refuse ? call('people.decideWarrant', { id: record.id, sign: false, note: words }) : call('people.resolveWarrant', { id: record.id, status: 'requested', reason: words })))) return
        writing = null
        toast(refuse ? 'Refused. The officer was told.' : 'Sent to a judge again', 'success')
    }

    const arrest = () => run(async () => {
        const warrant = record.id
        const id = await arrestOnWarrant(record)
        if (id && warrant === params.id && can('reports.view')) open('report', { id })
    })

    // Issued at once, or asked for and then decided on. An unsigned one has no end yet.
    const unsigned = $derived(kind === 'warrant' && ['requested', 'denied', 'withdrawn'].includes(record?.status))
    const warrantFacts = (w) => [
        ...(w.asked_name ? [[unsigned || w.decided_at ? 'Asked by' : 'Issued by', w.asked_name]] : []),
        [unsigned || w.decided_at ? 'Asked' : 'Issued', dateTime(w.created_at)],
        ...(w.decided_at ? [[unsigned ? 'Refused by' : 'Signed by', w.decided_name || 'Unknown'], [unsigned ? 'Refused' : 'Signed', dateTime(w.decided_at)]] : []),
        unsigned ? ['Valid for', `${w.hours} hours once signed`] : ['Expires', dateTime(w.expires_at)],
        ...(w.resolved_at && ['served', 'closed'].includes(w.status) ? [[WARRANT_STATUS[w.status].label, dateTime(w.resolved_at)]] : []),
    ]
    const facts = $derived(!record ? [] : kind === 'warrant' ? warrantFacts(record) : [
        ['Bank fine', money(record.fine)],
        ['Fine status', record.fine_status === 'none' ? 'No fine' : statusText(record.fine_status)],
        ['Jail', `${record.jail_months} months`],
        ['Jail status', statusText(record.jail_status)],
        ['Reduction', `${record.reduction}%`],
        ['Licence points', record.points],
        ['Fine goes to', fineDestination(record)],
        ['Deposit', !record.destination_status || record.destination_status === 'none' ? 'No deposit' :
            record.destination_status === 'pending' ? 'Awaiting deposit' : statusText(record.destination_status)],
    ])
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {:else if !record}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1">
                <h1 class="truncate" title={record.title}>{record.title}</h1>
                <div class="facts">
                    {#if kind === 'warrant'}<Badge status={WARRANT_STATUS[record.display_status]} />{/if}
                    <Visibility value={record.visibility} />
                    <span>{kind === 'sentence' ? 'Sentence' : record.scope ? 'Search warrant' : 'Arrest warrant'}</span>
                    <span>{dateTime(record.created_at)}</span>
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                {#if kind === 'warrant'}
                    {@const past = record.display_status === 'expired'}
                    {@const arrests = record.can.arrest && !past && !record.scope && record.citizenid && can('reports.view')}
                    {#if record.can.close}<Button variant="subtle" disabled={busy} onclick={() => resolve('closed')}>Close warrant</Button>{/if}
                    {#if record.can.withdraw}<Button variant="subtle" disabled={busy} onclick={() => resolve('withdrawn')}>Withdraw</Button>{/if}
                    {#if record.can.ask}<Button disabled={busy} onclick={() => write('ask')}>Ask again</Button>{/if}
                    {#if past && record.can.expire}<Button disabled={busy} onclick={() => resolve('expired')}>Confirm expiry</Button>{/if}
                    {#if record.can.serve && !past}<Button variant={arrests ? 'subtle' : undefined} disabled={busy} onclick={() => resolve('served')}>Mark served</Button>{/if}
                    {#if record.arrestReport && record.citizenid && can('reports.view')}<Button disabled={busy} onclick={() => open('report', { id: record.arrestReport })}>Open arrest report</Button>
                    {:else if arrests}<Button disabled={busy} onclick={arrest}>Arrest on this warrant</Button>{/if}
                    {#if record.can.decide}
                        <Button variant="danger" disabled={busy} onclick={() => write('refuse')}>Refuse</Button>
                        <Button disabled={busy} onclick={sign}><Icon name="check" size={16} /> Sign</Button>
                    {/if}
                {/if}
                {#if record.canCollect && record.fine_status === 'outstanding'}<Button disabled={busy} onclick={() => act('people.collectFine')}>Collect fine now</Button>{/if}
                {#if record.canJail && record.jail_status === 'manual_required'}<Button disabled={busy} onclick={() => act('people.applyJail')}>Apply jail</Button>{/if}
            </div>
        </header>

        {#if record.status === 'denied'}
            <div class="notice flex-none" style="--tone: var(--tone-red)">
                <p class="font-semibold">Refused by {record.decided_name || 'a judge'}</p>
                <p class="mt-0.5 whitespace-pre-line">{record.decided_note}</p>
            </div>
        {:else if record.status === 'requested'}
            <div class="notice flex-none" style="--tone: var(--tone-amber)">
                <p class="font-semibold">{record.can.decide ? 'This waits for your signature' : 'This waits for a judge'}</p>
                {#if record.decided_note}<p class="mt-0.5 whitespace-pre-line">Refused before by {record.decided_name || 'a judge'}: {record.decided_note}</p>
                {:else if record.mine}<p class="mt-0.5">You are told when it is signed or refused.</p>{/if}
            </div>
        {/if}

        <div class="cols">
            <div>
                <Card title="Details">
                    <div class="row">
                        <span class="flex-1 text-[13px] text-dim">Citizen</span>
                        {#if record.citizenid}<RefChip type="person" id={record.citizenid} />{:else}<span class="text-sm text-dim">Restricted</span>{/if}
                    </div>
                    {#if record.report}
                        <div class="row"><span class="flex-1 text-[13px] text-dim">From report</span><RefChip type="report" id={record.report} /></div>
                    {/if}
                    <dl class="values">
                        {#each facts as [label, value] (label)}<div><dt>{label}</dt><dd class="first-letter:uppercase">{value}</dd></div>{/each}
                    </dl>
                </Card>

                {#if record.canJail && ['applying', 'failed'].includes(record.jail_status)}
                    {@const failed = record.jail_status === 'failed'}
                    <Card title={failed ? 'Review failed jail application' : 'Resolve interrupted jail'}>
                        <div class="flex flex-col gap-2" data-no-draft>
                            <p class="text-[13px] text-muted">Check the prison record before acting. If the outcome is uncertain, leave this receipt open for review.</p>
                            <TextField label="Prison record evidence and reason" bind:value={jailReason} maxlength={500} />
                            {#if failed}
                                <label class="flex items-center gap-2 text-sm"><input type="checkbox" bind:checked={jailVerified} />I verified whether this term was added.</label>
                                <Button variant="subtle" disabled={busy || !jailReason.trim() || !jailVerified} onclick={() => resetJail('allow_retry')}>Allow retry</Button>
                            {/if}
                            <Button disabled={busy || !jailReason.trim() || (failed && !jailVerified)} onclick={() => resetJail('mark_time_set')}>Mark jail time set</Button>
                        </div>
                    </Card>
                {/if}
                {#if record.canEdit && ['charging', 'pending_review'].includes(record.fine_status)}
                    <Card title="Resolve uncertain payment">
                        <p class="text-sm text-muted">Check the payment evidence first. This records the result and takes no money from the citizen.</p>
                        <TextField label="Review evidence and reason" bind:value={reviewReason} maxlength={500} />
                        <div class="grid grid-cols-2 gap-2">
                            <Button variant="subtle" disabled={busy || !reviewReason.trim()} onclick={() => review('waived')}>Waive fine</Button>
                            <Button disabled={busy || !reviewReason.trim()} onclick={() => review('paid_bank')}>Confirm bank payment</Button>
                        </div>
                    </Card>
                {/if}
            </div>

            <div>
                {#if record.scope}<Card title="What may be searched"><p class="text-[15px] leading-6 font-semibold whitespace-pre-line">{record.scope}</p></Card>{/if}
                {#if record.reason}<Card title="Reason"><p class="text-sm leading-6 whitespace-pre-line">{record.reason}</p></Card>{/if}
                {#if !record.scope || record.charges.length}
                {#if kind === 'sentence' && record.outcome}<SentenceOutcome outcome={record.outcome} />{/if}
                <Card title="Charges" count={record.charges.length}>
                    {#each record.charges as charge (charge.id)}
                        <div class="row">
                            <div class="min-w-0 flex-1">
                                <p class="text-sm font-semibold">{charge.title}{charge.count > 1 ? ` ×${charge.count}` : ''}</p>
                                <p class="sub">
                                    <span>{charge.code}</span>
                                    <span class="capitalize">{charge.class}</span>
                                    <span>{money(charge.fine * (charge.count || 1))}</span>
                                    <span>{charge.jail_months * (charge.count || 1)} months</span>
                                    <span>{charge.points * (charge.count || 1)} points</span>
                                </p>
                            </div>
                        </div>
                    {:else}<p class="text-sm text-dim">No charges.</p>{/each}
                    <p class="text-[13px] text-dim">As the penal code was on that day.</p>
                </Card>
                {/if}
            </div>

            <div>
                <RecordTools type={kind} id={record.id} bind:tags={record.tags} canEdit={record.canAccess} access={record.canAccess} />
                {#if record.canExpunge}
                    <Card title="Judicial order">
                        {#if record.expungeBlocked}
                            <p class="text-sm text-muted">{orderErrors[record.expungeBlocked]}</p>
                        {:else}
                            <Button variant="subtle" disabled={busy} onclick={() => write('expunge')}>Expunge sentence</Button>
                        {/if}
                    </Card>
                {/if}
                <Backlinks type={kind} id={record.id} />
            </div>
        </div>
    {/if}
</div>

{#if writing === 'expunge' && record?.canExpunge && !record.expungeBlocked}
    <Modal title="Expunge sentence?" onclose={() => busy || (writing = null)}>
        <p class="text-sm text-muted">This hides <strong>{record.title}</strong> from ordinary history, searches and links. The original sentence, payments and evidence stay on file. A justice administrator can reverse this order.</p>
        <TextArea label="Reason for expungement" bind:value={words} maxlength={500} rows={4} />
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => (writing = null)}>Cancel</Button>
            <Button variant="danger" disabled={busy || !words.trim()} onclick={send}>Expunge sentence</Button>
        {/snippet}
    </Modal>
{:else if writing && writing !== 'expunge' && record}
    <Modal title={writing === 'refuse' ? 'Refuse this warrant' : 'Ask a judge again'} onclose={() => busy || (writing = null)}>
        <TextArea label={writing === 'refuse' ? 'Why' : 'Reason'} bind:value={words} maxlength={writing === 'refuse' ? 500 : 2000} rows={4}
            placeholder={writing === 'refuse' ? 'What is missing. The officer reads this and can ask again.' : 'What happened, and what shows it'} />
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => (writing = null)}>Cancel</Button>
            <Button variant={writing === 'refuse' ? 'danger' : undefined} disabled={busy || !words.trim()} onclick={send}>{writing === 'refuse' ? 'Refuse warrant' : 'Ask a judge'}</Button>
        {/snippet}
    </Modal>
{/if}
