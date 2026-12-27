<script>
    // What follows from a suspect's charges: one sentence and one warrant for each report.
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, errorText, statusText, WARRANT_STATUS } from '../people/api.js'
    import ChargeForm from '../people/ChargeForm.svelte'
    import { canProcess } from '../people/negotiations.js'
    import Badge from '$lib/components/Badge.svelte'
    import { money } from '$lib/format.js'
    import { can, session } from '$lib/session.svelte.js'
    import { open } from '$lib/router.svelte.js'
    import { toast } from '$lib/ui.svelte.js'

    let { report, cid, charges, existing = {}, onsaved } = $props()
    let form = $state(null), busy = $state(false)

    async function jail() {
        busy = true
        try {
            const result = await call('people.applyJail', { id: existing.sentence.id })
            if (result.reason === 'too_far') toast('Stand within 15 metres of the person.', 'error')
            else if (result.jail_status === 'manual_required') toast('Check the person is online, the term and the prison service.', 'error')
            await onsaved()
        } catch (err) { toast(errorText(err), 'error') }
        finally { busy = false }
    }
</script>

{#if can('people.view')}
    <div class="flex flex-wrap items-center gap-2 border-t border-line pt-2">
        {#if existing.sentence}
            {@const s = existing.sentence}
            <Badge status={{ label: 'Processed', tone: 'green' }} />
            <button class="text-left text-sm hover:underline" onclick={() => open('people-sentence', { id: s.id })}>
                {money(s.fine)} ({s.fine_status === 'none' ? 'No fine' : statusText(s.fine_status)}), {s.jail_months} months ({statusText(s.jail_status)})
            </button>
            {#if !website && s.canJail && s.jail_status === 'manual_required'}<Button size="sm" disabled={busy} onclick={jail}>Apply jail</Button>{/if}
        {:else if !website && charges.length && canProcess(session.me) && can('sentences.create')}
            <Button size="sm" onclick={() => (form = 'sentence')}>Record sentence</Button>
        {/if}
        {#if existing.warrant}
            <Button size="sm" variant="subtle" onclick={() => open('people-warrant', { id: existing.warrant.id })}>Warrant: {(WARRANT_STATUS[existing.warrant.status]?.label ?? existing.warrant.status).toLowerCase()}</Button>
        {:else if charges.length && (can('warrants.create') || can('warrants.request'))}
            <Button size="sm" variant="subtle" onclick={() => (form = 'warrant')}>New warrant</Button>
        {/if}
    </div>
{/if}

{#if form}
    <ChargeForm kind={form} person={{ citizenid: cid }} {report} lines={charges} onclose={() => (form = null)} onsaved={async () => { form = null; await onsaved() }}
        rights={{ warrant: can('warrants.create'), askWarrant: can('warrants.request'), reduce: can('sentences.reduce'), jail: can('sentences.jail') }} />
{/if}
