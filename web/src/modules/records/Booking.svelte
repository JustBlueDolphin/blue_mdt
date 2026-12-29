<script>
    // What follows from a suspect's charges: one sentence and one warrant for each report.
    import { Button } from '$kit'
    import { call, errorText, statusText, WARRANT_STATUS } from '../people/api.js'
    import ChargeForm from '../people/ChargeForm.svelte'
    import { canProcess, warrantRights } from '../people/negotiations.js'
    import Badge from '$lib/components/Badge.svelte'
    import { money } from '$lib/format.js'
    import { can, session } from '$lib/session.svelte.js'
    import { open } from '$lib/router.svelte.js'
    import { toast } from '$lib/ui.svelte.js'

    let { report, cid, charges, existing = {}, onsaved } = $props()
    let form = $state(null), busy = $state(false)
    const rights = $derived({
        ...warrantRights(session.me, can),
        reduce: can('sentences.reduce') && canProcess(session.me, 'sentences.reduce'),
        jail: can('sentences.jail'),
    })
    const canSentence = $derived(!existing.sentence && charges.length > 0 &&
        can('sentences.create') && canProcess(session.me, 'sentences.create'))
    const canWarrant = $derived(!existing.warrant && charges.length > 0 && (rights.warrant || rights.askWarrant))

    async function jail() {
        busy = true
        try {
            const result = await call('people.applyJail', { id: existing.sentence.id })
            if (result.reason === 'too_far') toast('Stand within 15 metres of the person.', 'error')
            else if (result.jail_status === 'failed') toast('Open the sentence receipt to review custody with the prison.', 'error')
            else if (result.jail_status === 'manual_required') toast('Check the person is online, the term and the prison service.', 'error')
            await onsaved()
        } catch (err) { toast(errorText(err), 'error') }
        finally { busy = false }
    }
</script>

{#if can('people.view') && (existing.sentence || existing.warrant || canSentence || canWarrant)}
    <div class="flex flex-wrap items-center gap-2 border-t border-line pt-2">
        {#if existing.sentence}
            {@const s = existing.sentence}
            <Badge status={{ label: 'Processed', tone: 'green' }} />
            <button class="text-left text-sm hover:underline" onclick={() => open('people-sentence', { id: s.id })}>
                {money(s.fine)} ({s.fine_status === 'none' ? 'No fine' : statusText(s.fine_status)}), {s.jail_months} months ({statusText(s.jail_status)})
            </button>
            {#if s.canJail && s.jail_status === 'manual_required'}<Button size="sm" disabled={busy} onclick={jail}>Apply jail</Button>{/if}
        {:else if canSentence}
            <Button size="sm" onclick={() => (form = 'sentence')}>Record sentence</Button>
        {/if}
        {#if existing.warrant}
            <Button size="sm" variant="subtle" onclick={() => open('people-warrant', { id: existing.warrant.id })}>Warrant: {(WARRANT_STATUS[existing.warrant.status]?.label ?? existing.warrant.status).toLowerCase()}</Button>
        {:else if canWarrant}
            <Button size="sm" variant="subtle" onclick={() => (form = 'warrant')}>New warrant</Button>
        {/if}
    </div>
{/if}

{#if can('people.view') && (form === 'sentence' && canSentence || form === 'warrant' && canWarrant)}
    <ChargeForm kind={form} person={{ citizenid: cid }} {report} lines={charges} onclose={() => (form = null)} onsaved={async () => { form = null; await onsaved() }}
        {rights} />
{/if}
