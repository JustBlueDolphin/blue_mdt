<script>
    import { onDestroy } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import ChargeForm from '../people/ChargeForm.svelte'
    import { canProcess } from '../people/negotiations.js'
    import { fail } from './util.js'

    let { person, doc = null, hearingId = null, onlinked } = $props()
    let busy = $state(false), options = $state(null), form = $state(null), source = $state(null)
    let active = true
    onDestroy(() => { active = false })
    const eligible = $derived(person.role === 'defendant' && can('people.view'))
    const canRecord = $derived(eligible && can('sentences.create') && canProcess(session.me, 'sentences.create'))
    const canView = $derived(eligible && can('sentences.view'))
    const context = $derived([session.generation, person.citizenid, hearingId, doc?.id].join('/'))
    const current = $derived(source?.context === context)
    const canLookUp = $derived(canView && can('court.view') && !!(doc || hearingId))

    function choose(option) {
        if (!active || !current) return
        options = null
        if (option.sentence) {
            if (canView) open('people-sentence', { id: option.sentence })
        } else if (canRecord && source.canRecord) form = option
    }

    async function start() {
        if (busy) return
        const started = context
        busy = true
        try {
            const result = await call('people.sentenceOptions', {
                citizenid: person.citizenid, ...(hearingId ? { hearing: hearingId } : { doc: doc.id }),
            })
            if (!active || started !== context) return
            // Empty Lua arrays can arrive as objects. Only a confirmed empty
            // result should offer the option of a separate, manual sentence.
            const choices = result?.count === 0 ? [] : result?.options
            if (!Array.isArray(choices) || choices.length !== result.count) throw new Error('Could not load sentencing options. Try again.')
            source = { context: started, doc: result.doc, canRecord: result.canRecord }
            if (choices.length === 1) choose(choices[0])
            else if (choices.length || (canRecord && source.canRecord)) options = choices
            else toast('No visible sentence is linked to this defendant.', 'info')
        } catch (err) { if (active && started === context) fail(err) }
        finally { busy = false }
    }

    async function saved({ id }) {
        // The sentence already exists even if the second, separately authorised write fails.
        if (!active || !current) return
        form = null
        if (source.doc) {
            try {
                const latest = await call('courts.doc', { id: source.doc })
                if (!active || !current) return
                if (latest.can.edit) {
                    if (!latest.links.some((l) => l.type === 'sentence' && l.id === id)) {
                        await call('courts.updateDoc', { id: source.doc, links: [...latest.links, { type: 'sentence', id }] })
                    }
                    await onlinked?.()
                } else toast('Sentence recorded. A document editor can link it to the filing.', 'info')
            } catch {
                if (active && current) toast('Sentence recorded. Add it to the court document under Linked records.', 'info')
            }
        }
        if (active && current && canView) open('people-sentence', { id })
    }
</script>

{#if canRecord || canLookUp}
    <Button size="sm" variant="subtle" disabled={busy} onclick={start}>{canRecord ? 'Sentence' : 'View sentence'}</Button>
{/if}
{#if current && options && (canRecord || canLookUp)}
    <Modal title={`Sentencing for ${person.name || person.citizenid}`} onclose={() => (options = null)}>
        {#each options as option (option.sentence ? 'sentence:' + option.sentence : 'report:' + option.report)}
            {#if option.sentence ? canView : canRecord}
                <button class="row text-sm" onclick={() => choose(option)}>{option.label} • {option.sentence ? 'View sentence' : 'Record sentence'}</button>
            {/if}
        {:else}
            <p class="text-sm text-muted">No linked sentence or charged report is available for this defendant.</p>
            {#if canRecord && source.canRecord}
                <Button onclick={() => choose({})}>Record a separate sentence</Button>
            {/if}
        {/each}
    </Modal>
{/if}
{#if current && form && canRecord}
    <ChargeForm kind="sentence" {person} report={form.report} lines={form.lines}
        rights={{ reduce: can('sentences.reduce') && canProcess(session.me, 'sentences.reduce'), jail: can('sentences.jail') }}
        onclose={() => (form = null)} onsaved={saved} />
{/if}
