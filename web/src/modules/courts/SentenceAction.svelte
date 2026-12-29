<script>
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call } from '$lib/api.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import ChargeForm from '../people/ChargeForm.svelte'
    import { canProcess } from '../people/negotiations.js'
    import { fail } from './util.js'

    let { person, doc = null, docId = null, onlinked } = $props()
    let busy = $state(false), options = $state(null), form = $state(null), source = $state(null)
    const eligible = $derived(!website && person.role === 'defendant' && can('people.view'))
    const canRecord = $derived(eligible && can('sentences.create') && canProcess(session.me, 'sentences.create'))
    const canView = $derived(eligible && can('sentences.view'))
    // Hearings supply only the document ID. Resolve its links on demand.
    const canLookUp = $derived(canView && (doc
        ? doc.links?.some(link => link.type === 'sentence' || link.type === 'report' && can('reports.view'))
        : docId && can('court.view')))

    function choose(option) {
        options = null
        if (option.sentence) {
            if (canView) open('people-sentence', { id: option.sentence })
        } else if (canRecord) form = option
    }

    async function start() {
        if (busy) return
        busy = true
        try {
            source = doc ?? (docId && can('court.view') ? await call('courts.doc', { id: docId }) : null)
            const cid = person.citizenid
            const choices = []
            for (const link of source?.links ?? []) {
                if (link.type === 'sentence' && canView) {
                    const row = await call('people.record', { kind: 'sentence', id: link.id })
                    if (row.citizenid === cid) return choose({ sentence: link.id })
                }
                if (link.type !== 'report' || !can('reports.view')) continue
                const report = await call('records.reports.get', { id: link.id })
                const sentence = report.bookings?.[cid]?.sentence?.id
                const lines = report.charges.filter((c) => c.citizenid === cid)
                if (sentence ? canView : canRecord && lines.length) {
                    choices.push({ sentence, report: report.id, label: '#' + report.number + ' ' + report.title, lines })
                }
            }
            if (choices.length > 1) options = choices
            else if (choices.length || canRecord) choose(choices[0] ?? {})
            else toast('No visible sentence is linked to this defendant.', 'info')
        } catch (err) { fail(err) }
        finally { busy = false }
    }

    async function saved({ id }) {
        // The sentence already exists even if the second, separately authorised write fails.
        form = null
        if (source?.can.edit) {
            try {
                const latest = await call('courts.doc', { id: source.id })
                if (!latest.links.some((l) => l.type === 'sentence' && l.id === id)) {
                    await call('courts.updateDoc', { id: source.id, links: [...latest.links, { type: 'sentence', id }] })
                }
                await onlinked?.()
            } catch {
                toast('Sentence recorded. Add it to the court document under Linked records.', 'info')
            }
        } else if (source) toast('Sentence recorded. A document editor can link it to the filing.', 'info')
        open('people-sentence', { id })
    }
</script>

{#if canRecord || canLookUp}
    <Button size="sm" variant="subtle" disabled={busy} onclick={start}>{canRecord ? 'Sentence' : 'View sentence'}</Button>
{/if}
{#if options && (canRecord || canLookUp)}
    <Modal title="Choose a report" onclose={() => (options = null)}>
        {#each options as option (option.report)}
            {#if option.sentence ? canView : canRecord}
                <button class="row text-sm" onclick={() => choose(option)}>{option.label} • {option.sentence ? 'View sentence' : 'Record sentence'}</button>
            {/if}
        {/each}
    </Modal>
{/if}
{#if form && canRecord}
    <ChargeForm kind="sentence" {person} report={form.report} lines={form.lines}
        rights={{ reduce: can('sentences.reduce') && canProcess(session.me, 'sentences.reduce'), jail: can('sentences.jail') }}
        onclose={() => (form = null)} onsaved={saved} />
{/if}
