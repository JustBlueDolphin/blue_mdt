<script>
    // Record a sentence, or issue or ask for a warrant. From a report the charges are the ones of its suspect
    // (`report` and `lines`), elsewhere they come from the penal code. Without a person it starts with the choice of one.
    import { onMount, untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from './api.js'
    import { messages, negotiationRequest, preview } from './negotiations.js'
    import ChargeTerms from './ChargeTerms.svelte'
    import { limit, money, quantity } from '$lib/format.js'
    import { session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Chips from '$lib/components/Chips.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'

    let { kind, person = null, rights = {}, report = null, lines = null, onclose, onsaved } = $props()

    // The form keeps the charges it was opened with: the server refuses them when the report changed since.
    const fixed = untrack(() => lines?.map((l) => ({ ...l, jail_months: l.jail, role: 'principal', edits: {} })))
    const warrant = untrack(() => kind === 'warrant')
    const request = crypto.randomUUID()
    // A judge signs. Whoever else may issue at once may still leave it to a judge.
    const judge = $derived(session.me?.departments?.some((d) => d.type === 'doj' && d.active))
    const asks = $derived(rights.askWarrant && !(judge && rights.warrant))

    let chosen = $state(null)
    let search = $state(false)
    let title = $state('')
    let hours = $state(72)
    let scope = $state('')
    let reason = $state('')
    let reduction = $state(0)
    let rules = $state(null)
    let rulesError = $state(null)
    let deal = $state('')
    let note = $state('')
    let picked = $state(fixed ?? [])
    let query = $state('')
    let table = $state()
    let busy = $state(false)
    let error = $state(null)

    const cid = $derived(person?.citizenid ?? chosen?.id)
    const sum = (key) => picked.reduce((s, c) => s + c[key] * c.count, 0)
    const quote = $derived(rules && preview(picked, rules, deal, reduction ?? 0, note))
    const dealOptions = $derived([{ value: '', label: rules?.deals.length ? 'No plea deal' : 'No deals configured' }, ...(rules?.deals ?? []).map(d => ({
        value: d.id, label: `${d.name} · ${d.time}× jail · ${d.fine}× fine`,
    }))])
    const refused = $derived(warrant ? limit(hours, 1, 720) : limit(reduction ?? 0, 0, 50))
    const fallback = $derived((search ? scope.trim() : picked.map((c) => c.title).join(', ')).slice(0, 160))
    const name = $derived(warrant ? 'New warrant' : 'Record sentence')
    const change = (charge, by) => (picked = picked.map((c) => (c.id === charge.id ? { ...c, count: c.count + by } : c)))

    async function loadRules() {
        rulesError = null
        const generation = session.generation
        try {
            const data = await call('people.negotiations')
            if (generation !== session.generation) rulesError = errorText('session_changed')
            else rules = { ...data, deals: Array.isArray(data.deals) ? data.deals : [] }
        } catch (err) {
            rulesError = messages[err.code] ?? errorText(err)
        }
    }
    onMount(() => { if (!warrant) loadRules() })

    const missing = (ask) =>
        !cid ? 'Choose the citizen.'
        : search && !scope.trim() ? 'Say what may be searched.'
        : !search && !picked.length ? 'Add at least one charge.'
        : ask && !reason.trim() ? 'Say why a judge should sign it.'
        : null

    // Who heard about the request, so the officer knows whom to call.
    const told = ({ judges, others }) =>
        judges ? (judges === 1 ? 'Sent to the judge on duty' : `Sent to ${judges} judges on duty`)
        : others ? 'No judge is on duty. A supervisor who can sign it was told.'
        : 'Saved. No judge is on duty: it waits on their start page.'

    async function save(ask = false) {
        if (busy || refused || !warrant && (!quote || quote.error)) return
        error = missing(ask)
        if (error) return
        const generation = session.generation
        busy = true
        const data = { request, id: cid, title: title.trim() || fallback }
        if (report) data.report = report
        if (!search && fixed) data.proof = fixed.map((l) => `${l.id}:${l.count}`).join(',')
        else if (!search) data.charges = picked.map(({ id, count }) => ({ id, count }))
        if (warrant) Object.assign(data, { hours: Number(hours), reason }, search ? { search, scope } : {})
        else {
            data.reduction = Number(reduction ?? 0)
            data.negotiation = negotiationRequest(picked, rules, quote, note)
        }
        try {
            const result = await call(!warrant ? 'people.sentence' : ask ? 'people.requestWarrant' : 'people.issueWarrant', data)
            if (generation !== session.generation) return
            toast(!warrant ? `Sentence recorded: ${money(result.fine)}, ${quantity(result.jail_months, 'month')}` : ask ? told(result) : 'Warrant issued', 'success')
            await onsaved(result)
        } catch (err) {
            error = err.code === 'stale' ? 'The charges changed. Open this form again to review them.' : messages[err.code] ?? errorText(err)
        } finally {
            busy = false
        }
    }
</script>

<Modal title={person?.name ? `${name}: ${person.name}` : name} width={search || fixed && warrant ? 560 : fixed ? 720 : 900} onclose={() => busy || onclose()}>
    {#if !person}<RecordPicker label="Citizen" types={['person']} bind:value={chosen} placeholder="Name or citizen number" />
    {:else if !person.name}<div><RefChip type="person" id={cid} /></div>{/if}
    {#if warrant}
        <div class="flex"><Chips options={[{ value: false, label: 'Arrest' }, { value: true, label: 'Search' }]} value={search} all={null} onchange={(v) => (search = v)} /></div>
    {/if}
    {#if search}<TextArea label="What may be searched" bind:value={scope} maxlength={300} rows={2} placeholder="House at 14 Alta Street, white Sultan BLUE 42" />{/if}
    <div class="flex flex-wrap gap-3">
        <TextField class="min-w-[min(100%,200px)] flex-1" label="Title" disabled={busy} bind:value={title} maxlength={160} placeholder={fallback || (search ? 'Named after the place' : 'Named after the charges')} />
        {#if warrant}<TextField label="Valid for (hours, 1 to 720)" type="number" bind:value={hours} error={refused} />
        {:else if rights.reduce && rules?.canReduce}
            <div class="w-48" data-no-draft><TextField label="Reduction (percent, 0 to 50)" type="number" bind:value={reduction} error={refused} disabled={busy || !reduction && !!(quote?.negotiated || quote?.financial)} /></div>
        {/if}
    </div>
    {#if warrant}<TextArea label="Reason" bind:value={reason} maxlength={2000} rows={3} placeholder="What happened, and what shows it" hint={asks ? 'The judge decides on this.' : null} />{/if}

    {#if !warrant && !rules}
        {#if rulesError}
            <p role="alert" class="text-sm text-danger">{rulesError}</p>
            <div><Button size="sm" variant="subtle" onclick={loadRules}>Try again</Button></div>
        {:else}<p role="status" class="text-sm text-dim">Loading sentence terms…</p>{/if}
    {:else if fixed && !search}
        <div class="flex flex-col gap-2.5">
            {#each picked as line, i (line.id)}
                {#if warrant}
                    <div class="row text-sm"><span class="w-14 flex-none font-semibold text-muted">{line.code}</span><span class="min-w-0 flex-1">{line.title}</span>{#if line.count > 1}<span class="text-muted">{line.count} times</span>{/if}</div>
                {:else}
                    <ChargeTerms bind:charge={picked[i]} row={quote.rows[i]} {rules} {busy} />
                {/if}
            {/each}
        </div>
    {:else if !search}
        <div class="charge-picker grid flex-none gap-5">
            <div class="flex h-[320px] min-w-0 flex-col gap-2">
                <SearchInput bind:value={query} placeholder="Code or offence" onsearch={() => table?.reload(1)} />
                <DataTable bind:this={table} perPage={10} class="bg-transparent! p-0! shadow-none!" columns={[{ key: 'title' }]} load={(p) => call('people.charges', { ...p, query })} empty="No charges found.">
                    {#snippet cell(row)}
                        {@const on = picked.some((c) => c.id === row.id)}
                        <div class="flex items-center gap-3">
                            <div class="min-w-0 flex-1">
                                <p class="wrap-anywhere font-semibold">{row.title}</p>
                                <p class="sub"><span>{row.code}</span><span>{money(row.fine)}</span><span>{quantity(row.jail_months, 'month')}</span></p>
                            </div>
                            <Button size="sm" variant="subtle" disabled={busy || on || picked.length >= 30} onclick={() => (picked = [...picked, { ...row, count: 1, role: 'principal', edits: {} }])}>{on ? 'Added' : 'Add'}</Button>
                        </div>
                    {/snippet}
                </DataTable>
            </div>
            <div class="flex max-h-[320px] min-w-0 flex-col gap-2">
                <h3 class="label flex h-9 items-center">{picked.length ? `Charges (${picked.length} of 30)` : 'Charges'}</h3>
                <div class="flex min-h-0 flex-1 flex-col gap-2.5 overflow-y-auto px-2">
                    {#each picked as charge, i (charge.id)}
                        {#snippet counts()}
                            <button type="button" class="step" aria-label="One fewer" disabled={charge.count <= 1 || busy} onclick={() => change(charge, -1)}>−</button>
                            <span class="w-6 text-center text-sm font-semibold">{charge.count}</span>
                            <button type="button" class="step" aria-label="One more" disabled={charge.count >= 99 || busy} onclick={() => change(charge, 1)}>+</button>
                            <button type="button" class="step hover:text-danger" aria-label="Remove charge" disabled={busy} onclick={() => (picked = picked.filter((c) => c.id !== charge.id))}><Icon name="x" size={13} /></button>
                        {/snippet}
                        {#if warrant}
                            <div class="row flex-none">
                                <div class="min-w-0 flex-1">
                                    <p class="wrap-anywhere text-sm font-semibold">{charge.title}</p>
                                    <p class="sub"><span>{charge.code}</span><span>{money(charge.fine * charge.count)}</span><span>{quantity(charge.jail_months * charge.count, 'month')}</span></p>
                                </div>
                                {@render counts()}
                            </div>
                        {:else}
                            <ChargeTerms bind:charge={picked[i]} row={quote.rows[i]} {rules} {busy} compact>{@render counts()}</ChargeTerms>
                        {/if}
                    {:else}<p class="text-sm text-dim">Add at least one charge from the penal code.</p>{/each}
                </div>
            </div>
        </div>
    {/if}

    {#if warrant && !search && picked.length}
        <dl class="values"><div><dt>Fine</dt><dd>{money(sum('fine'))}</dd></div><div><dt>Jail</dt><dd>{quantity(sum('jail_months'), 'month')}</dd></div></dl>
    {:else if quote && picked.length}
        {#if rules.canNegotiate || rules.canAdjust}
            <div class="flex flex-wrap items-start gap-3 border-t border-line pt-3" data-no-draft>
                {#if rules.canNegotiate}
                    <Select class="flex-1" label="Plea deal" options={dealOptions} bind:value={deal} disabled={busy || !rules.deals.length} />
                {/if}
                <TextField class="flex-1" label={quote.edited ? 'Reason for adjustments' : 'Negotiation notes (optional)'} bind:value={note} maxlength={500} disabled={busy} />
            </div>
        {/if}
        {#if quote.deal || reduction > 0}
            <p class="text-[13px] text-muted">Before the {quote.deal ? 'plea deal' : 'reduction'} · {money(quote.before.fine)} and {quantity(quote.before.jail, 'month')}</p>
        {/if}
    {/if}
    {#if !warrant && rules}<p class="text-[13px] text-dim">{fixed ? 'Processing adds this sentence to the citizen’s record. ' : ''}The bank charges the fine now or leaves it outstanding. {rights.jail ? 'Jail time starts when the citizen is within 15 metres.' : 'Jail time is applied from the sentence.'} Parole and points are recorded only.</p>{/if}

    {#snippet footer()}
        <div class="flex min-w-0 flex-1 flex-col gap-3">
            {#if quote && picked.length && (!quote.error || quote.error === 'reason_required')}
                <dl class="values grid-cols-5" aria-live="polite" aria-label="Sentence totals">
                    <div><dt>Fine</dt><dd>{money(quote.totals.fine)}</dd></div>
                    <div><dt>Jail</dt><dd>{quantity(quote.totals.jail, 'month')}</dd></div>
                    <div><dt>Parole (RP)</dt><dd>{quantity(quote.totals.parole, 'month')}</dd></div>
                    <div><dt>Points (RP)</dt><dd>{quote.totals.points}</dd></div>
                    <div><dt>Licence points</dt><dd>{quote.totals.licencePoints}</dd></div>
                </dl>
            {/if}
            <div class="flex flex-wrap items-center justify-end gap-2">
                {#if quote?.error}<p class="mr-auto text-sm text-danger" role="alert">{messages[quote.error] ?? refused ?? 'Check the charge details.'}</p>
                {:else if error}<p class="mr-auto text-sm text-danger" role="alert">{error}</p>{/if}
                <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
                {#if !warrant}<Button disabled={busy || !!refused || !quote || !!quote.error} onclick={() => save()}>{busy ? 'Saving…' : fixed ? 'Mark as processed' : 'Record sentence'}</Button>
                {:else}
                    {#if rights.warrant}<Button variant={asks ? 'subtle' : undefined} disabled={busy || !!refused} onclick={() => save()}>{asks ? 'Issue it now' : 'Issue warrant'}</Button>{/if}
                    {#if asks}<Button disabled={busy || !!refused} onclick={() => save(true)}>Ask a judge</Button>{/if}
                {/if}
            </div>
        </div>
    {/snippet}
</Modal>

<style>
    .charge-picker {
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 290px), 1fr));
    }

    .charge-picker :global(table) {
        table-layout: fixed;
    }

    .values.grid-cols-5 {
        grid-template-columns: repeat(auto-fit, minmax(90px, 1fr));
        gap: 6px 12px;
    }
</style>
