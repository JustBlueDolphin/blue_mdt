<script>
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call } from '$lib/api.js'
    import { open } from '$lib/router.svelte.js'
    import { can } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import ChargeForm from '../people/ChargeForm.svelte'
    import { fail } from './util.js'

    let { person, doc = null, docId = null, onlinked } = $props()
    let busy = $state(false), options = $state(null), form = $state(null), source = $state(null)

    function choose(option) {
        options = null
        if (option.sentence) open('people-sentence', { id: option.sentence })
        else form = option
    }

    async function start() {
        if (busy) return
        busy = true
        try {
            source = doc ?? (docId && can('court.view') ? await call('courts.doc', { id: docId }) : null)
            const cid = person.citizenid
            const choices = []
            for (const link of source?.links ?? []) {
                if (link.type === 'sentence' && can('sentences.view')) {
                    const row = await call('people.record', { kind: 'sentence', id: link.id })
                    if (row.citizenid === cid) return choose({ sentence: link.id })
                }
                if (link.type !== 'report' || !can('reports.view')) continue
                const report = await call('records.reports.get', { id: link.id })
                const sentence = report.bookings?.[cid]?.sentence?.id
                const lines = report.charges.filter((c) => c.citizenid === cid)
                if (sentence || lines.length) choices.push({ sentence, report: report.id, label: '#' + report.number + ' ' + report.title, lines })
            }
            if (choices.length > 1) options = choices
            else choose(choices[0] ?? {})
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

{#if !website && person.role === 'defendant' && can('sentences.create') && can('people.view')}
    <Button size="sm" variant="subtle" disabled={busy} onclick={start}>Sentence</Button>
{/if}
{#if options}
    <Modal title="Choose a report" onclose={() => (options = null)}>
        {#each options as option (option.report)}
            <button class="row text-sm" onclick={() => choose(option)}>{option.label} • {option.sentence ? 'View sentence' : 'Record sentence'}</button>
        {/each}
    </Modal>
{/if}
{#if form}
    <ChargeForm kind="sentence" {person} report={form.report} lines={form.lines} rights={{ reduce: can('sentences.reduce'), jail: can('sentences.jail') }}
        onclose={() => (form = null)} onsaved={saved} />
{/if}
