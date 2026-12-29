<script>
    import { Button } from '$kit'
    import { call, cityDeposit, errorText, fineDestination, onPush, statusText } from './api.js'
    import { money } from '$lib/format.js'
    import { can, session } from '$lib/session.svelte.js'
    import { canProcess } from './negotiations.js'
    import Negotiations from './Negotiations.svelte'
    import { confirm } from '$lib/ui.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'

    const PER_PAGE = 20
    const UNSURE = 'A missing transaction log does not prove a payment failed. Retry only after confirming the credit never reached the destination. Leave uncertain payments for review.'
    const routes = [
        { value: 'remove', label: 'Remove money from circulation' },
        { value: 'city', label: 'City court collections' },
        { value: 'business', label: 'Business account' },
    ]

    let deposits = $state([])
    let page = $state(1)
    let total = $state(0)
    let selected = $state(null)
    let reason = $state('')
    let balance = $state(null)
    let reference = $state(null)
    let verified = $state(false)
    let route = $state('remove')
    let business = $state('')
    const destination = $derived(route === 'city' ? '@city' : route === 'business' ? business.trim() : '')
    let loading = $state(true)
    let busy = $state(false)
    let error = $state(null)
    let saved = $state(null)

    async function loadDeposits() {
        const result = await call('people.unsettledDeposits', { page, perPage: PER_PAGE })
        deposits = result.rows
        total = result.total
    }

    async function load() {
        loading = true
        try {
            await loadDeposits()
            const setting = (await call('people.settings')).destination
            route = setting === '@city' ? 'city' : setting ? 'business' : 'remove'
            business = route === 'business' ? setting : ''
            saved = null
            error = null
        } catch (e) {
            error = errorText(e)
        } finally {
            loading = false
        }
    }

    $effect(() => {
        load()
    })
    $effect(() => onPush('people.changed', () => loadDeposits().catch((e) => (error = errorText(e)))))

    async function select(row) {
        selected = row
        error = null
        reason = ''
        balance = null
        reference = null
        verified = false
        try {
            const evidence = await call('people.depositBalance', { id: row.id })
            if (selected !== row) return
            balance = evidence.balance ?? null
            reference = evidence.reference ?? null
        } catch (e) {
            if (selected === row) error = errorText(e)
        }
    }

    const ASK = {
        retry: { title: 'Retry this deposit once?', body: UNSURE, confirm: 'Retry deposit' },
        deposited: { title: 'Confirm this deposit?', body: UNSURE, confirm: 'Mark deposited' },
        cancelled: { title: 'Cancel this deposit?', body: 'Record why this account will not receive the fine. This does not refund the citizen.', confirm: 'Cancel deposit' },
    }

    async function resolve(action) {
        const row = selected
        if (busy || !row || !(await confirm(ASK[action])) || selected !== row) return
        busy = true
        try {
            await call('people.resolveDeposit', { id: row.id, action, reason, balance, reference, verified })
            selected = null
            await loadDeposits()
            error = null
        } catch (e) {
            error = errorText(e)
        } finally {
            busy = false
        }
    }

    async function turn(to) {
        page = to
        try {
            await loadDeposits()
        } catch (e) {
            error = errorText(e)
        }
    }

    async function save() {
        busy = true
        saved = null
        const target = destination
        try {
            await call('people.saveSettings', { destination: target })
            saved = target
            error = null
        } catch (e) {
            error = errorText(e)
        } finally {
            busy = false
        }
    }

    const checked = $derived(!busy && reason.trim() && verified && selected?.fine_status === 'paid_bank'
        && (cityDeposit(selected) ? !!reference : balance !== null))
</script>

<div class="page">
    <header class="card head"><h1 class="flex-1">People settings</h1></header>

    {#if error && !selected}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {/if}

    {#if loading}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <div class="cols">
            <div>
                <Card title="Where fines go">
                    {#snippet actions()}<Button size="sm" disabled={busy || (route === 'business' && !/^[a-zA-Z0-9_]+$/.test(destination))} onclick={save}>{busy ? 'Saving…' : 'Save'}</Button>{/snippet}
                    <Select label="Destination" bind:value={route} options={routes} disabled={busy} />
                    {#if route === 'business'}
                        <TextField label="Business job name" bind:value={business} maxlength={64} disabled={busy} />
                    {/if}
                    <p class="text-[13px] text-dim">Police and DOJ share this setting. It applies to new sentences only.</p>
                    {#if saved === destination}<p role="status" class="text-sm text-success">Saved.</p>{/if}
                </Card>
            </div>

            <div class="wide">
                {#if can('people.manage') && canProcess(session.me, 'people.manage') &&
                    can('people.negotiations') && canProcess(session.me, 'people.negotiations')}
                    <Negotiations />
                {/if}
                <Card title="Unsettled deposits" count={total}>
                    <p class="text-[13px] text-dim">Fines that were paid but may not have reached the account. They stay here until someone resolves them.</p>
                    {#each deposits as row (row.id)}
                        <div class="row">
                            <div class="min-w-0 flex-1">
                                <p class="text-sm font-semibold">{money(row.fine)} to {fineDestination(row)}</p>
                                <p class="sub"><span>Sentence {row.id}</span><span>Payment: {statusText(row.fine_status)}</span><span>Deposit: {row.destination_status === 'pending' ? 'awaiting' : statusText(row.destination_status)}</span></p>
                            </div>
                            <Button size="sm" variant="subtle" disabled={busy} onclick={() => select(row)}>Review deposit</Button>
                        </div>
                    {:else}<p class="text-sm text-dim">No unsettled deposits.</p>{/each}
                    {#if total > PER_PAGE}<Pagination {page} perPage={PER_PAGE} {total} onchange={turn} />{/if}
                </Card>
            </div>
        </div>
    {/if}
</div>

{#if selected}
    <Modal title={`Deposit to ${fineDestination(selected)}`} draftKey={selected.id} width={640} onclose={() => !busy && (selected = null)}>
        {#if error}<p class="text-sm text-danger" role="alert">{error}</p>{/if}
        <dl class="values">
            <div><dt>Fine</dt><dd>{money(selected.fine)}</dd></div>
            {#if cityDeposit(selected)}
                <div><dt>City ledger reference</dt><dd>{reference ?? 'Unavailable'}</dd></div>
            {:else}
                <div><dt>Balance of the account now</dt><dd>{balance === null ? 'Unavailable' : money(balance)}</dd></div>
            {/if}
        </dl>
        <p class="text-sm text-muted">{UNSURE}</p>
        <TextField label="Account check evidence and reason" bind:value={reason} maxlength={500} />
        <label class="flex items-center gap-2 text-sm"><input type="checkbox" bind:checked={verified} />
            {cityDeposit(selected) ? 'I checked this reference in the city ledger and verified the outcome.' : 'I checked the account balance with the business and verified the outcome.'}
        </label>
        {#snippet footer()}
            <Button variant="danger" disabled={busy || !reason.trim()} onclick={() => resolve('cancelled')}>Cancel deposit</Button>
            <Button variant="subtle" disabled={!checked || (selected.destination_status !== 'retry_claimed' && selected.deposit_retry > 0)} onclick={() => resolve('retry')}>Retry deposit once</Button>
            <Button disabled={!checked || ['pending', 'retry_claimed'].includes(selected.destination_status)} onclick={() => resolve('deposited')}>Mark deposited</Button>
        {/snippet}
    </Modal>
{/if}
