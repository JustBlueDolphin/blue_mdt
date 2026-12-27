<script>
    import { Button } from '$kit'
    import TextArea from '$lib/components/TextArea.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import { money, status } from './common.js'
    import { actions } from './actions.svelte.js'

    let { home, refresh } = $props()
    const action = actions(() => refresh())
    let selected = $state(null)
    let reason = $state('')
    const button = $derived(selected?.frozen ? 'Lift freeze' : 'Freeze account')

    function close() {
        selected = null
        reason = ''
    }
    async function order() {
        const { job, label, frozen, balance } = selected
        if (await action.run('order', { job, on: !frozen, reason }, frozen ? 'Freeze lifted.' : 'Account frozen.', {
            title: button + '?', confirm: button, danger: !frozen,
            body: label + ' has a balance of ' + money(balance) + '. ' + reason.trim(),
        })) close()
    }
</script>

<Card title="Department accounts" count={home.departments.length}>
    <p class="text-sm text-muted">Frozen accounts can receive deposits. Purchases and withdrawals stop, and the treasury pays wages.</p>
    {#each home.departments as dept (dept.job)}
        <div class="row flex-wrap">
            <div class="min-w-0 flex-1 basis-40 in-[.narrow]:basis-full">
                <p class="break-words text-[15px] font-semibold">{dept.label}</p>
                {#if dept.frozenReason}<p class="sub break-words">{dept.frozenReason}</p>{/if}
            </div>
            <span class="text-right text-sm font-semibold tabular-nums in-[.narrow]:mr-auto">{money(dept.balance)}</span>
            <span class="w-20"><Badge status={dept.frozen ? status.frozen : { label: 'Open', tone: 'green' }} /></span>
            <Button size="sm" variant={dept.frozen ? 'subtle' : 'danger'} class="w-32" disabled={!home.enabled} onclick={() => selected = dept}>
                {dept.frozen ? 'Lift freeze' : 'Freeze account'}
            </Button>
        </div>
    {/each}
</Card>

{#if selected}
    <Modal title={button} onclose={close}>
        <dl class="values">
            <div><dt>Department</dt><dd>{selected.label}</dd></div>
            <div class="text-right tabular-nums"><dt>Balance</dt><dd>{money(selected.balance)}</dd></div>
        </dl>
        {#if selected.frozenReason}<p class="break-words text-sm text-muted">{selected.frozenReason}</p>{/if}
        <TextArea label="Reason for the order" maxlength={255} bind:value={reason} />
        {#snippet footer()}
            <Button variant="subtle" onclick={close}>Cancel</Button>
            <Button variant={selected.frozen ? 'filled' : 'danger'} disabled={!home.enabled || action.busy || !reason.trim()} onclick={order}>{button}</Button>
        {/snippet}
    </Modal>
{/if}
