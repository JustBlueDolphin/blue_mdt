<script>
    import { Button } from '$kit'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { actions } from './actions.svelte.js'
    import { labels, money, options, whole } from './common.js'

    let { home, give = false, refresh, onclose } = $props()
    const action = actions(() => refresh())
    let recipient = $state(null)
    let amount = $state(null)
    let reason = $state('')
    const job = $derived(give ? recipient : home.job)
    const label = $derived(home.departments.find((d) => d.job === job)?.label ?? labels[job])
    const valid = $derived(whole(amount, 1, 2147483647))
    const title = $derived(give ? 'Give money' : 'Ask for money')

    async function submit() {
        const question = {
            title: give ? 'Give money?' : 'Send request?',
            body: (give ? 'Give ' : 'Request ') + money(amount) + (give ? ' to ' : ' for ') + label + '? ' + reason.trim(),
            confirm: give ? 'Give money' : 'Send request',
        }
        if (await action.run(give ? 'transferFunds' : 'requestFunds', { job, amount, reason }, give ? payment : 'Request sent to City Hall.', question)) onclose()
    }
    function payment(row) {
        if (row?.state === 'paid') return 'Payment made.'
        if (row?.state === 'judge') return row.answer || 'Sent to a judge for signature.'
        return row?.answer || 'Check Requests for the payment status.'
    }
</script>

<Modal {title} {onclose}>
    {#if give}
        <Select label="Department" options={options(home.departments)} placeholder="Choose a department" bind:value={recipient} />
    {:else}
        <dl class="values"><div><dt>Department</dt><dd>{label}</dd></div></dl>
    {/if}
    <TextField label="Amount in dollars" type="number" bind:value={amount} error={amount != null && !valid ? 'Enter a positive whole dollar amount.' : null} />
    <TextArea label="Reason" maxlength={255} rows={3} bind:value={reason} />
    <p class="text-sm text-muted">City Hall can pay each department up to {money(home.judgeLimit)} in 24 hours. A judge must sign larger payments.</p>
    {#snippet footer()}
        <Button variant="subtle" onclick={onclose}>Cancel</Button>
        <Button disabled={!home.enabled || action.busy || !job || !valid || !reason.trim()} onclick={submit}>{give ? title : 'Send request'}</Button>
    {/snippet}
</Modal>
