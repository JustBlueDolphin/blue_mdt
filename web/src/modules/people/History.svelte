<script>
    // A citizen's warrants or sentences as one box of their profile.
    import { call, WARRANT_STATUS } from './api.js'
    import { Button } from '$kit'
    import { open } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { toast, toastError } from '$lib/ui.svelte.js'
    import { dateTime, money } from '$lib/format.js'
    import Badge from '$lib/components/Badge.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import TextArea from '$lib/components/TextArea.svelte'

    let { id, kind, refresh = 0 } = $props()
    let revision = $state(0)
    let allowed = $state(null)
    let expanded = $state(null)
    let order = $state(null)
    let reason = $state('')
    let busy = $state(false)
    const key = $derived([id, kind, refresh, session.generation, revision].join(':'))

    async function load(p) {
        const token = key
        const result = await call('people.records', { ...p, person: id, kind })
        if (key === token) allowed = result.canReview ? token : null
        return result
    }

    async function restore() {
        if (busy || order?.key !== key) return
        const token = key
        busy = true
        try {
            await call('people.restore', { id: order.sentence, version: order.version, reason })
            if (token === key) {
                toast('Sentence restored to its original visibility.', 'success')
                order = null
                reason = ''
                revision++
            }
        } catch (error) {
            if (token === key) toastError(error)
        } finally {
            busy = false
        }
    }
</script>

<DataTable title={kind === 'warrant' ? 'Warrants' : 'Arrests and sentences'} columns={[{ key: 'title' }]} {key} perPage={5}
    {load} onrowclick={(row) => open(`people-${kind}`, { id: row.id })} empty={kind === 'warrant' ? 'No warrants.' : 'No sentences.'}>
    {#snippet cell(row)}
        <div class="flex items-center gap-3">
            <div class="min-w-0 flex-1">
                <p class="truncate font-semibold">{row.title}</p>
                <p class="sub">
                    {#if kind === 'warrant'}<span>{row.scope ? 'Search warrant' : 'Arrest warrant'}</span>{/if}
                    <span>{dateTime(row.created_at)}</span>
                    {#if kind === 'sentence'}<span>{money(row.fine)}</span><span>{row.jail_months} months</span>{/if}
                </p>
            </div>
            {#if kind === 'warrant'}<Badge status={WARRANT_STATUS[row.display_status ?? row.status]} />{/if}
        </div>
    {/snippet}
</DataTable>

{#if kind === 'sentence' && allowed === key}
    <Button variant="subtle" onclick={() => (expanded = expanded === key ? null : key)}>
        {expanded === key ? 'Hide expungement orders' : 'Review expungement orders'}
    </Button>
    {#if expanded === key}
        <DataTable title="Expungement orders" columns={[{ key: 'title' }]} {key} perPage={5}
            load={(p) => call('people.expungements', { ...p, id })} empty="No expungement orders on file.">
            {#snippet cell(row)}
                <div class="grid gap-1">
                    <p class="font-semibold break-words">{row.title}</p>
                    <p class="sub"><span>{row.action === 'restore' ? 'Restored' : 'Expunged'} by {row.author}</span><span>{dateTime(row.at)}</span></p>
                    <p class="text-sm whitespace-pre-wrap break-words">{row.reason}</p>
                    {#if row.canRestore}
                        <div><Button variant="subtle" onclick={() => { order = { ...row, key }; reason = '' }}>Restore sentence</Button></div>
                    {/if}
                </div>
            {/snippet}
        </DataTable>
    {/if}
    {#if order?.key === key && expanded === key}
        <Modal title="Restore sentence?" onclose={() => busy || (order = null)}>
            <p class="text-sm text-muted">This returns <strong>{order.title}</strong> to its original readers and records your reason. Payments and custody stay unchanged.</p>
            <TextArea label="Reason for restoration" bind:value={reason} maxlength={500} rows={4} />
            {#snippet footer()}
                <Button variant="subtle" disabled={busy} onclick={() => (order = null)}>Cancel</Button>
                <Button disabled={busy || !reason.trim()} onclick={restore}>Restore sentence</Button>
            {/snippet}
        </Modal>
    {/if}
{/if}
