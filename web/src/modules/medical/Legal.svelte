<script>
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import FileView from './FileView.svelte'
    import { explain } from './common.js'
    import { medicalRights } from './index.js'

    let { params, tab, navigation } = $props()
    const rights = $derived(medicalRights())
    const canOpen = $derived(rights.orders)
    const judge = $derived(rights.judge && can('medicalorders.create'))
    const canWithdraw = $derived(rights.judge && can('medicalorders.withdraw'))
    let person = $state(null), docket = $state(null), warning = $state(null), file = $state(null)
    let error = $state(''), busy = $state(false)
    let request = 0, alertRequest = 0
    const selection = () => ({ id: person?.id, caseId: docket?.id })

    function reset() {
        request++
        error = ''
        file = null
        busy = false
    }
    async function check(id) {
        const token = ++alertRequest
        warning = null
        if (!id || !rights.warning) return
        try {
            const result = await call('medical.warning', { id })
            if (token === alertRequest) warning = result.warning ?? ''
        } catch (err) { if (token === alertRequest) error = explain(err) }
    }
    async function read(page = 1) {
        if (!canOpen || !person || !docket) return
        const token = ++request
        busy = true
        error = ''
        try {
            const result = await call('medical.disclosure', { ...selection(), page })
            if (token !== request) return
            if (!Array.isArray(result.history.rows)) result.history.rows = []
            file = result
        } catch (err) {
            if (token === request) { file = null; error = explain(err) }
        } finally { if (token === request) busy = false }
    }
    async function order(withdraw = false) {
        if (withdraw ? !canWithdraw : !judge) return
        const data = selection()
        if (!await confirm({
            title: withdraw ? 'Withdraw this order?' : 'Order disclosure?',
            body: withdraw ? 'The case will lose access to this patient file.' : 'Police and DOJ readers of this open case can read the file. Every opening is logged.',
            confirm: withdraw ? 'Withdraw' : 'Order disclosure', danger: withdraw,
        })) return
        if (person?.id !== data.id || docket?.id !== data.caseId || (withdraw ? !canWithdraw : !judge)) return
        busy = true
        try {
            if (withdraw) await call('medical.withdraw', data)
            else await call('medical.order', data)
            reset()
            toast(withdraw ? 'Order withdrawn.' : 'Disclosure ordered.', 'success')
            if (!withdraw) await read()
        } catch (err) { error = explain(err) }
        finally { busy = false }
    }
    $effect(() => {
        if (params.id) person = { id: params.id, type: 'person' }
    })
    $effect(() => {
        const id = person?.id
        reset()
        check(id)
        return onPush('policy.changed', () => {
            reset()
            check(id)
        })
    })
</script>

{#snippet selectionFields()}
    <RecordPicker types={['person']} label="Citizen" placeholder="Name or citizen ID" bind:value={person} disabled={busy} onchange={() => { docket = null; reset() }} />
    {#if canOpen}
        <RecordPicker types={['case']} label="Open case" placeholder="Case number or title" bind:value={docket} disabled={busy} onchange={reset} />
    {/if}
{/snippet}

{#snippet policy()}
    {#if canOpen}
        <p class="text-sm text-muted">You need a court order to read a file. Each opening is logged.</p>
    {:else if !rights.records}
        <p class="text-sm text-muted">Case disclosure is unavailable because Records is disabled. You can still check released warnings.</p>
    {/if}
    {#if error}<p class="text-sm text-danger" role="alert">{error}</p>{/if}
{/snippet}

{#if file && canOpen}
    <div class="page">
        <FileView {file} {tab} {navigation} page={read}>
            {#snippet actions()}
                {#if canOpen}
                    {#if file.withdraw && canWithdraw}<Button variant="danger" disabled={busy} onclick={() => order(true)}>Withdraw order</Button>{/if}
                    <Button onclick={reset}>Close file</Button>
                {/if}
            {/snippet}
            {#snippet orderDetails()}
                <Card title="Medical order">
                    {@render selectionFields()}
                    {@render policy()}
                </Card>
            {/snippet}
        </FileView>
    </div>
{:else}
    <div class="page scroll">
        <header class="card head">
            <h1 class="flex-1">{canOpen ? 'Medical orders' : 'Medical warnings'}</h1>
            {@render navigation()}
        </header>
        {#if rights.warning && person && warning}
            <p class="notice break-words" style="--tone: var(--tone-amber)"><strong class="mr-2 text-[var(--tone)]">Medical alert</strong>{warning}</p>
        {/if}
        <Card title={canOpen ? 'Case disclosure' : 'Medical warnings'}>
            <div class="grid gap-3 {canOpen ? 'grid-cols-[1fr_1fr]' : ''}">
                {@render selectionFields()}
            </div>
            {#if person && warning === ''}<p class="text-sm text-dim">No warning released.</p>{/if}
            <div class="flex flex-wrap items-center gap-3">
                <div class="mr-auto">{@render policy()}</div>
                {#if canOpen}
                    {#if judge}<Button variant="subtle" disabled={busy || !person || !docket} onclick={() => order()}>Order disclosure</Button>{/if}
                    <Button disabled={busy || !person || !docket} onclick={() => read()}>Open for case</Button>
                {/if}
            </div>
        </Card>
    </div>
{/if}
