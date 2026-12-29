<script>
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, errorText, onPush, statusText } from './api.js'
    import { money } from '$lib/format.js'
    import { can, session } from '$lib/session.svelte.js'
    import { canProcess } from './negotiations.js'
    import Negotiations from './Negotiations.svelte'
    import { confirm } from '$lib/ui.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import TextField from '$lib/components/TextField.svelte'

    const PER_PAGE = 20
    const UNSURE = 'A deposit can reach the account even when the transaction log is missing. Check the account balance with the business. If the outcome is still uncertain, mark it deposited to avoid a second payment. Retry only with evidence that the first attempt failed before crediting the account.'

    let deposits = $state([])
    let page = $state(1)
    let total = $state(0)
    let selected = $state(null)
    let reason = $state('')
    let balance = $state(null)
    let verified = $state(false)
    let destination = $state('')
    let loading = $state(true)
    let busy = $state(false)
    let error = $state(null)
    let saved = $state(false)

    async function loadDeposits() {
        const result = await call('people.unsettledDeposits', { page, perPage: PER_PAGE })
        deposits = result.rows
        total = result.total
    }

    async function load() {
        loading = true
        try {
            await loadDeposits()
            destination = (await call('people.settings')).destination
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
        reason = ''
        balance = null
        verified = false
        try {
            balance = (await call('people.depositBalance', { id: row.id })).balance
        } catch (e) {
            error = errorText(e)
        }
    }

    const ASK = {
        retry: { title: 'Retry this deposit once?', body: UNSURE, confirm: 'Retry deposit' },
        deposited: { title: 'Confirm this deposit?', body: UNSURE, confirm: 'Mark deposited' },
        cancelled: { title: 'Cancel this deposit?', body: 'Record why this account will not receive the fine. This does not refund the citizen.', confirm: 'Cancel deposit' },
    }

    async function resolve(action) {
        if (!(await confirm(ASK[action]))) return
        busy = true
        try {
            await call('people.resolveDeposit', { id: selected.id, action, reason, balance, verified })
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
        saved = false
        try {
            await call('people.saveSettings', { destination })
            saved = true
            error = null
        } catch (e) {
            error = errorText(e)
        } finally {
            busy = false
        }
    }

    // What every way out of an unsettled deposit asks for first.
    const checked = $derived(!busy && reason.trim() && verified && balance !== null && selected?.fine_status === 'paid_bank')
</script>

<div class="page">
    <header class="card head"><h1 class="flex-1">People settings</h1></header>

    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {/if}

    {#if loading}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <div class="cols">
            <div>
                <Card title="Where fines go">
                    {#snippet actions()}{#if !website}<Button size="sm" disabled={busy} onclick={save}>{busy ? 'Saving…' : 'Save'}</Button>{/if}{/snippet}
                    <TextField label="Business job name" bind:value={destination} maxlength={64} disabled={website} placeholder="Nobody (the money is removed)" />
                    {#if website}
                        <p class="text-[13px] text-dim">Use the in-game MDT to change where fines go.</p>
                    {:else}
                        <p class="text-[13px] text-dim">Police and DOJ share this account. Leave it empty and the money leaves the city. It counts for new sentences.</p>
                    {/if}
                    {#if saved}<p role="status" class="text-sm text-success">Saved.</p>{/if}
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
                                <p class="text-sm font-semibold">{money(row.fine)} to {row.destination}</p>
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
    <Modal title={`Deposit to ${selected.destination}`} draftKey={selected.id} width={640} onclose={() => (selected = null)}>
        <dl class="values">
            <div><dt>Fine</dt><dd>{money(selected.fine)}</dd></div>
            <div><dt>Balance of the account now</dt><dd>{balance === null ? 'Unavailable' : money(balance)}</dd></div>
        </dl>
        <p class="text-sm text-muted">{UNSURE}</p>
        <TextField label="Account check evidence and reason" bind:value={reason} maxlength={500} />
        <label class="flex items-center gap-2 text-sm"><input type="checkbox" bind:checked={verified} />I checked the account balance with the business and the evidence supports this action.</label>
        {#snippet footer()}
            <Button variant="danger" disabled={busy || !reason.trim()} onclick={() => resolve('cancelled')}>Cancel deposit</Button>
            <Button variant="subtle" disabled={!checked || (selected.destination_status !== 'retry_claimed' && selected.deposit_retry > 0)} onclick={() => resolve('retry')}>Retry deposit once</Button>
            <Button disabled={!checked || ['pending', 'retry_claimed'].includes(selected.destination_status)} onclick={() => resolve('deposited')}>Mark deposited</Button>
        {/snippet}
    </Modal>
{/if}
