<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import Icon from '$lib/components/Icon.svelte'
    import { router } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { labels, money, snapshot, status, taxes, tone, whole } from './common.js'
    import { actions } from './actions.svelte.js'

    let { home, refresh } = $props()
    const action = actions(() => refresh())
    const columns = [
        { key: 'number', label: 'Budget' }, { key: 'state', label: 'Status' }, { key: 'by', label: 'Written by' },
        { key: 'signed', label: 'Decision' }, { key: 'weekly', label: 'Per week', align: 'right' },
    ]
    const visibleColumns = $derived(router.dock ? columns.filter(c => c.key === 'number' || c.key === 'weekly') : columns)
    let table = $state()
    let selected = $state(null)
    let form = $state(null)
    let reason = $state('')
    let preview = $state(null)
    let previewError = $state('')
    const editing = $derived(form !== null)
    const validLines = $derived(editing && Object.values(form.lines).every((n) => whole(n, 0, 5000000)))
    const validRates = $derived(editing && taxes.every((k) => whole(form.rates[k], 0, home.maxRate)))
    const validShares = $derived(editing && Object.values(form.halves).every((n) => whole(n, 0, 100)))
    const signing = $derived(home.rights.sign && selected?.state === 'waiting' && !selected.mine)
    const disabled = $derived(action.busy || !home.enabled)

    $effect(() => {
        home
        untrack(() => table?.reload())
    })

    // Only City Hall's server preview adds the proposed amounts. Never display an old result while typing.
    $effect(() => {
        preview = null
        previewError = ''
        if (!validLines) return
        const lines = { ...form.lines }
        let current = true
        const timer = setTimeout(async () => {
            try {
                const result = await call('budget.preview', { lines })
                if (current) preview = result
            } catch (err) {
                if (current) previewError = errorText(err)
            }
        }, 300)
        return () => { current = false; clearTimeout(timer) }
    })

    export function review() {
        selected = home.waiting
    }
    function close() {
        selected = form = null
        reason = ''
    }
    function edit(row) {
        const source = row ?? home.active
        form = { lines: { ...source.lines }, rates: { ...source.rates }, halves: { ...source.halves }, note: row?.note ?? '' }
    }
    async function save() {
        const payload = { ...form, id: selected?.id, previous: selected && snapshot(selected) }
        if (await action.run('saveDraft', payload, 'Draft saved.')) close()
    }
    async function decide(name, agree = true) {
        const row = selected
        const [button, message, detail] = name === 'deleteDraft'
            ? ['Delete draft', 'Draft deleted.', 'This draft will be removed.']
            : name === 'submit'
                ? ['Submit', 'Sent to a judge.', 'A judge will review the budget.']
                : agree
                    ? ['Sign budget', 'Budget signed.', 'This replaces the current budget immediately.']
                    : ['Send back', 'Budget sent back.', 'City Hall will receive your reason.']
        const rates = taxes.map((k) => labels[k] + ' ' + row.rates[k] + '%').join(', ')
        const fit = row.plan ? ' ' + row.plan.result + ' ' + money(row.plan.margin) + ' against the last 7 days of income.' : ''
        const payload = { id: row.id, previous: snapshot(row), agree, reason }
        if (await action.run(name, payload, message, {
            title: button + ' #' + row.number + '?', confirm: button, danger: !agree || name === 'deleteDraft',
            body: money(row.weekly) + ' per week.' + fit + ' ' + rates + '. Police keep ' + row.halves.fine + '% of fines and Justice keeps ' + row.halves.court + '%. ' + detail,
        })) close()
    }
</script>

<div class="flex flex-wrap items-center gap-3">
    {#if home.waiting}
        <Badge status={status.waiting} />
        <span class="text-sm font-semibold tabular-nums">#{home.waiting.number} at {money(home.waiting.weekly)} per week</span>
        <Button variant={home.rights.sign && !home.waiting.mine ? 'filled' : 'subtle'} onclick={review}>Review budget</Button>
    {:else}
        <h2 class="text-[15px] font-bold">Budget history</h2>
    {/if}
    <p class="min-w-0 flex-1 basis-72 text-[13px] text-muted">Only one budget can await signature. It takes effect automatically after {home.autoHours} hours.</p>
    {#if home.rights.draft}
        <Button variant={home.waiting && home.rights.sign && !home.waiting.mine ? 'subtle' : 'filled'} disabled={disabled || !home.active} onclick={() => edit(null)}>
            <Icon name="plus" size={16} /> New draft
        </Button>
    {/if}
</div>
<DataTable class="min-h-60! [&_table]:min-w-0!" bind:this={table} columns={visibleColumns} load={(query) => call('budget.budgets', query)} onrowclick={(row) => selected = row} empty="No budgets recorded yet.">
    {#snippet cell(row, column)}
        {#if column.key === 'number'}
            <span class="text-[15px] font-semibold">#{row.number}</span>
            {#if router.dock}
                <span class="ml-2"><Badge status={status[row.state]} /></span>
                <p class="sub wrap-anywhere"><span>By {row.byName || 'State'}</span><span>{dateTime(row.at)}</span></p>
                {#if row.auto || row.signedName}
                    <p class="sub wrap-anywhere">
                        <span>{row.auto ? 'Automatic' : 'Decision by ' + row.signedName}</span>
                        {#if row.signedAt}<span>{dateTime(row.signedAt)}</span>{/if}
                    </p>
                {/if}
            {:else}
                <p class="sub">{dateTime(row.at)}</p>
            {/if}
        {:else if column.key === 'state'}
            <Badge status={status[row.state]} />
        {:else if column.key === 'by'}
            <span class="block max-w-48 break-words">{row.byName || 'State'}</span>
        {:else if column.key === 'signed'}
            <span class="block max-w-48 break-words">{row.auto ? 'Automatic' : row.signedName || 'None'}</span>
            {#if row.signedAt}<p class="sub">{dateTime(row.signedAt)}</p>{/if}
        {:else if column.key === 'weekly'}
            <span class="font-semibold tabular-nums">{money(row.weekly)}</span>
        {/if}
    {/snippet}
</DataTable>

{#snippet comparison(plan)}
    <div class="flex flex-wrap items-center justify-between gap-2 text-sm tabular-nums">
        <span>{money(plan.out)} per week against {money(plan.income)} income in the last 7 days</span>
        <Badge status={{ label: plan.result + ' ' + money(plan.margin), tone: tone(plan.result) }} />
    </div>
{/snippet}

{#if editing}
    <Modal title={selected ? 'Edit draft #' + selected.number : 'New budget draft'} width={820} onclose={close}>
        {#if preview}
            {@render comparison(preview)}
        {:else if previewError}<p class="text-sm text-danger">{previewError}</p>
        {:else if !validLines}<p class="text-sm text-danger">Enter whole dollars within the limits.</p>
        {:else}<p class="text-sm text-dim">Checking totals…</p>{/if}
        <div class="part">
            <h3 class="mb-2 text-[15px] font-bold">Weekly funding <span class="ml-2 text-[13px] font-normal text-muted">$0 to $5,000,000 per department</span></h3>
            <div class="grid grid-cols-4 items-end gap-3 in-[.narrow]:grid-cols-2!">
                {#each home.departments as d (d.job)}
                    <TextField label={d.label} type="number" bind:value={form.lines[d.job]} />
                {/each}
            </div>
        </div>
        <div class="part">
            <h3 class="mb-2 text-[15px] font-bold">Tax rates <span class="ml-2 text-[13px] font-normal text-muted">0 to {home.maxRate}%</span></h3>
            <div class="grid grid-cols-5 items-end gap-3 in-[.narrow]:grid-cols-2">
                {#each taxes as k (k)}<TextField label={labels[k] + ' %'} type="number" bind:value={form.rates[k]} />{/each}
            </div>
        </div>
        <div class="grid grid-cols-2 items-end gap-3">
            <TextField label="Police share of fines %" type="number" bind:value={form.halves.fine} />
            <TextField label="Justice share of court fines %" type="number" bind:value={form.halves.court} />
        </div>
        {#if !validRates || !validShares}<p class="text-sm text-danger">Enter whole percentages. Shares can be 0 to 100%.</p>{/if}
        <TextArea label="Budget note" maxlength={500} rows={2} bind:value={form.note} />
        {#snippet footer()}
            <Button variant="subtle" onclick={close}>Cancel</Button>
            <Button disabled={disabled || !preview || !validRates || !validShares} onclick={save}>Save draft</Button>
        {/snippet}
    </Modal>
{:else if selected}
    <Modal title={'Budget #' + selected.number} width={720} onclose={close}>
        <div class="facts break-words">
            <Badge status={status[selected.state]} />
            <span>By {selected.byName || 'State'}</span>
            <span>{dateTime(selected.at)}</span>
            {#if selected.auto}
                <span>In force automatically {dateTime(selected.signedAt)}</span>
            {:else if selected.signedName}
                <span>Decision by {selected.signedName}</span>
                {#if selected.signedAt}<span>{dateTime(selected.signedAt)}</span>{/if}
            {/if}
        </div>
        {#if selected.plan}{@render comparison(selected.plan)}{/if}
        {#if selected.note}<p class="whitespace-pre-wrap break-words text-sm">{selected.note}</p>{/if}
        {#if selected.state === 'rejected' && selected.reason}<p class="break-words text-sm text-danger">{selected.reason}</p>{/if}
        <div class="grid grid-cols-2 gap-5 text-sm tabular-nums in-[.narrow]:grid-cols-1">
            <div class="flex flex-col gap-2">
                <h3 class="flex justify-between text-[15px] font-bold">Per week <span>{money(selected.weekly)}</span></h3>
                {#each home.departments as d (d.job)}
                    <div class="row justify-between">
                        <span class="break-words">{d.label}</span><span class="font-semibold">{money(selected.lines[d.job])}</span>
                    </div>
                {/each}
            </div>
            <div class="flex flex-col gap-2">
                <h3 class="text-[15px] font-bold">Taxes and shares</h3>
                {#each taxes as k (k)}
                    <div class="row justify-between">{labels[k]} <span class="font-semibold">{selected.rates[k]}%</span></div>
                {/each}
                <div class="row justify-between">Police share of fines <span class="font-semibold">{selected.halves.fine}%</span></div>
                <div class="row justify-between">Justice share of court fines <span class="font-semibold">{selected.halves.court}%</span></div>
            </div>
        </div>
        {#if signing}
            <TextArea label="Reason if sending back" rows={2} maxlength={255} bind:value={reason} />
        {:else if selected.state === 'waiting' && selected.mine}
            <p class="text-sm text-muted">Another person must sign this budget.</p>
        {/if}
        {#snippet footer()}
            <Button variant="subtle" onclick={close}>{signing ? 'Cancel' : 'Close'}</Button>
            {#if selected.state === 'draft'}
                {#if home.rights.draft}
                    <Button variant="danger" {disabled} onclick={() => decide('deleteDraft')}>Delete draft</Button>
                    <Button variant="subtle" {disabled} onclick={() => edit(selected)}>Edit draft</Button>
                {/if}
                {#if home.rights.submit}<Button disabled={disabled || !!home.waiting} onclick={() => decide('submit')}>Submit</Button>{/if}
            {:else if signing}
                <Button variant="danger" disabled={disabled || !reason.trim()} onclick={() => decide('sign', false)}>Send back</Button>
                <Button {disabled} onclick={() => decide('sign')}>Sign budget</Button>
            {/if}
        {/snippet}
    </Modal>
{/if}
