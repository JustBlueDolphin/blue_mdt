<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import Chips from '$lib/components/Chips.svelte'
    import { router } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { actions } from './actions.svelte.js'
    import { money, options, status } from './common.js'
    import Transfer from './Transfer.svelte'

    let { home, refresh } = $props()
    const action = actions(() => refresh())
    const columns = [
        { key: 'job', label: 'Department' }, { key: 'reason', label: 'Reason' }, { key: 'amount', label: 'Amount', align: 'right' },
        { key: 'state', label: 'Status' },
    ]
    const states = ['open', 'judge', 'paid', 'refused'].map((value) => ({ value, label: status[value].label }))
    const visibleColumns = $derived(router.dock ? columns.filter(c => c.key === 'job' || c.key === 'amount') : columns)
    let table = $state()
    let selected = $state(null)
    let state = $state(null)
    let job = $state(null)
    let reason = $state('')
    let transfer = $state('')
    const judge = $derived(selected?.state === 'judge' && home.rights.sign && !selected.mine)
    const deciding = $derived(judge || (selected?.state === 'open' && home.rights.decide))
    const approve = $derived(judge ? 'Sign payment' : 'Approve')
    // Keep the server's pagination and date order within each group.
    function rank(row) {
        if (row.state === 'open') return home.rights.decide ? 0 : 1
        if (row.state === 'judge') return home.rights.sign && !row.mine ? 0 : 1
        return 2
    }
    async function load(query) {
        const result = await call('budget.requests', { ...query, job: job ?? undefined, state: state ?? undefined })
        if (!result.rows?.length) return result
        return { ...result, rows: [...result.rows].sort((a, b) => rank(a) - rank(b)) }
    }

    $effect(() => {
        home
        untrack(() => table?.reload())
    })
    function close() {
        selected = null
        reason = ''
    }
    async function decide(agree) {
        const { id, label, amount } = selected
        const button = agree ? approve : 'Refuse'
        const question = {
            title: button + ' request #' + id + '?', confirm: button, danger: !agree,
            body: button + ' ' + money(amount) + ' for ' + label + '? ' + (agree ? selected.reason : reason),
        }
        if (await action.run(judge ? 'signRequest' : 'decide', { id, agree, reason }, (result) => {
            if (!agree) return 'Request refused.'
            if (result?.state === 'paid') return 'Payment made.'
            if (result?.state === 'judge' && !judge) return result.answer || 'Sent to a judge for signature.'
            return result?.answer || 'Check the request for its payment status.'
        }, question)) close()
    }
</script>

<div class="flex flex-wrap items-center gap-3">
    <Chips options={states} value={state} onchange={(value) => state = value} />
    {#if home.rights.allRequests}
        <Select options={options(home.departments)} placeholder="All departments" bind:value={job} />
    {/if}
    <div class="ml-auto flex gap-2">
        {#if home.rights.ask}<Button variant={home.rights.decide ? 'subtle' : 'filled'} disabled={!home.enabled} onclick={() => transfer = 'ask'}>Ask for money</Button>{/if}
        {#if home.rights.decide}<Button disabled={!home.enabled} onclick={() => transfer = 'give'}>Give money</Button>{/if}
    </div>
</div>
<p class="text-[13px] text-muted">City Hall reviews requests first and can pay each department up to {money(home.judgeLimit)} in 24 hours. A judge must sign larger payments.</p>

<DataTable class="min-h-60! [&_table]:min-w-0!" bind:this={table} columns={visibleColumns} {load} key={[job, state].join('/')} onrowclick={(row) => selected = row}
    empty={job || state ? 'No requests match these filters.' : 'No funding requests yet.'}>
    {#snippet cell(row, column)}
        {#if column.key === 'job'}
            <p class="max-w-48 break-words text-[15px] font-semibold">{row.label}</p>
            {#if router.dock}
                <Badge status={status[row.state]} />
                <p class="mt-1 wrap-anywhere">{row.reason}</p>
                {#if row.answer}<p class="mt-1 wrap-anywhere text-[13px] text-muted">{row.answer}</p>{/if}
            {/if}
            <p class="sub">{#if router.dock}<span class="wrap-anywhere">{row.byName}</span>{/if}<span>#{row.id}</span><span>{dateTime(row.at)}</span></p>
        {:else if column.key === 'reason'}
            <p class="max-w-96 break-words">{row.reason}</p>
            <p class="sub max-w-96 break-words"><span>{row.byName}</span></p>
            {#if row.answer}<p class="mt-1 max-w-96 break-words text-[13px] text-muted">{row.answer}</p>{/if}
        {:else if column.key === 'amount'}
            <span class="font-semibold tabular-nums">{money(row.amount)}</span>
        {:else if column.key === 'state'}
            <Badge status={status[row.state]} />
        {/if}
    {/snippet}
</DataTable>

{#if transfer}
    <Transfer {home} {refresh} give={transfer === 'give'} onclose={() => transfer = ''} />
{:else if selected}
    <Modal title={'Request #' + selected.id} onclose={close}>
        <div class="flex flex-wrap items-center justify-between gap-2">
            <Badge status={status[selected.state]} />
            <strong class="tabular-nums">{money(selected.amount)}</strong>
        </div>
        <div class="break-words">
            <h3 class="text-[15px] font-semibold">{selected.label}</h3>
            <p class="sub"><span>{selected.byName}</span><span>{dateTime(selected.at)}</span></p>
        </div>
        <p class="whitespace-pre-wrap break-words text-sm">{selected.reason}</p>
        {#if selected.decidedName || selected.signedName}
            <dl class="values">
                {#if selected.decidedName}
                    <div>
                        <dt>City Hall</dt>
                        <dd>{selected.decidedName}</dd>
                        {#if selected.decidedAt}<dd><span class="sub font-normal">{dateTime(selected.decidedAt)}</span></dd>{/if}
                    </div>
                {/if}
                {#if selected.signedName}<div><dt>Judge</dt><dd>{selected.signedName}</dd></div>{/if}
            </dl>
        {/if}
        {#if selected.answer}<p class="break-words text-sm text-muted">{selected.answer}</p>{/if}
        {#if selected.mine && selected.state === 'judge'}<p class="text-sm text-muted">Another person must sign your request.</p>{/if}
        {#if deciding}<TextArea label="Reason if refusing" rows={2} maxlength={255} bind:value={reason} />{/if}
        {#snippet footer()}
            <Button variant="subtle" onclick={close}>{deciding ? 'Cancel' : 'Close'}</Button>
            {#if deciding}
                <Button variant="danger" disabled={action.busy || !home.enabled || !reason.trim()} onclick={() => decide(false)}>Refuse</Button>
                <Button disabled={action.busy || !home.enabled} onclick={() => decide(true)}>{approve}</Button>
            {/if}
        {/snippet}
    </Modal>
{/if}
