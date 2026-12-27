<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, onPush } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { router } from '$lib/router.svelte.js'
    import { ui } from '$lib/ui.svelte.js'
    import { dateTime } from '$lib/format.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Card from '$lib/components/Card.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import { explain } from './common.js'
    import { medicalRights } from './index.js'
    import Patient from './Patient.svelte'
    import Legal from './Legal.svelte'
    import Beds from './Beds.svelte'
    import IcuBoard from './IcuBoard.svelte'
    import Figures from './Figures.svelte'

    let { params = {}, tab } = $props()
    const { clinical, legal } = $derived(medicalRights())
    const views = $derived([
        { label: 'Patients', value: 'patients' },
        ...(can('medical.icu') ? [{ label: 'ICU', value: 'icu' }] : []),
        ...(can('medical.beds') ? [{ label: 'Beds', value: 'beds' }] : []),
        ...(can('medical.stats') ? [{ label: 'Service figures', value: 'figures' }] : []),
        ...(legal ? [{ label: 'Medical orders', value: 'orders' }] : []),
    ])
    let view = $state('patients'), selected = $state(null), query = $state(''), searched = $state('')
    let icuPage = $state(1)
    let callId = $state(''), run = $state(null), rows = $state([]), error = $state(''), busy = $state(false)
    let request = 0

    async function find(term = query, number = run?.id) {
        const token = ++request
        error = ''
        rows = []
        if (website && !term.trim()) {
            busy = false
            searched = ''
            run = null
            return
        }
        busy = true
        try {
            const result = await call('medical.search', { query: term, call: number || undefined })
            if (request !== token) return
            rows = Array.isArray(result.rows) ? result.rows : []
            run = result.call ?? null
            searched = term.trim()
        } catch (err) {
            if (request === token) { error = explain(err); run = null }
        } finally {
            if (request === token) busy = false
        }
    }
    function select(id, quick = false) {
        selected = { id, quick, run: run ? $state.snapshot(run) : null }
    }
    function show(value) {
        if (view === value) return
        view = value
        if (view === 'patients') find()
    }
    function unlink() {
        callId = ''
        run = null
        find(query, null)
    }
    function keydown(event) {
        if (event.defaultPrevented || event.ctrlKey || event.altKey || event.metaKey || event.repeat || ui.dialogs
            || event.target.closest?.('input,textarea,select,[contenteditable]') || router.active !== tab.key) return
        if (clinical && can('medical.treat') && !selected && view === 'patients' && rows.length === 1 && event.key.toLowerCase() === 'n') {
            event.preventDefault()
            select(rows[0].id, true)
        }
    }
    $effect(() => {
        const id = params.id, number = website ? undefined : params.call
        const intensive = params.view === 'icu' && can('medical.icu')
        if (clinical) untrack(() => {
            view = intensive ? 'icu' : 'patients'
            icuPage = 1
            selected = null
            run = null
            callId = String(number ?? '')
            if (id) select(id)
            else if (!intensive) find(website ? query : '', number)
        })
    })
    $effect(() => onPush('policy.changed', () => {
        if (clinical && !selected && view === 'patients') find()
    }))
</script>

<svelte:window onkeydown={keydown} />

{#snippet navigation()}
    {#if clinical && views.length > 1}
        <div class="flex w-full flex-wrap gap-3">
            <Chips options={views} value={view} all={null} onchange={show} />
        </div>
    {/if}
{/snippet}

{#if clinical && selected}
    {#key selected.id}
        <Patient {...selected} {tab} back={() => { selected = null; if (view === 'patients') find() }} />
    {/key}
{:else if clinical && view === 'patients'}
    <div class="page scroll">
        <header class="card head">
            <h1 class="flex-1">Patients</h1>
            <div class="flex flex-wrap items-center gap-2">
                <label class="label flex min-w-0 flex-1 items-center gap-2">
                    <span class="shrink-0">Find patient</span>
                    <SearchInput class="w-64 min-w-0 font-normal" bind:value={query} placeholder="Name or citizen ID" onsearch={(term) => find(term)} delay={200} />
                </label>
                {#if !website}<Button onclick={() => { query = ''; find('') }}><Icon name="users" size={16} /> Nearby</Button>{/if}
            </div>
            {#if !website}
                <div data-no-draft class="flex items-center gap-2">
                    <input class="h-9 w-28 bg-card px-3 text-sm" aria-label="Call number" placeholder="Call #" maxlength={10} bind:value={callId}
                        onkeydown={(e) => e.key === 'Enter' && find(query, callId)} />
                    <Button variant="subtle" disabled={!callId || busy} onclick={() => find(query, callId)}><Icon name="link" size={16} /> Link call</Button>
                </div>
            {/if}
            {@render navigation()}
        </header>

        {#if run}
            <div class="card flex-row items-center gap-3 px-4 py-3">
                <Icon name="radio" class="text-muted" />
                <div class="min-w-0 flex-1 break-words">
                    <p class="text-[15px] font-semibold">Call #{run.id} {run.code} {run.title}</p>
                    <p class="sub">{#if run.location}<span>{run.location}</span>{/if}{#if run.at}<span>{dateTime(run.at)}</span>{/if}</p>
                </div>
                <Button variant="subtle" size="sm" onclick={unlink}>Unlink</Button>
            </div>
        {/if}

        <Card title={website || searched ? 'Search results' : 'Patients within 5 m'} count={busy || error || (website && !searched) ? null : rows.length}>
            {#snippet actions()}
                {#if searched}<span class="text-[13px] text-dim">Up to 12 matches</span>{/if}
            {/snippet}
            {#if error}
                <p class="text-sm text-danger" role="alert">{error}</p>
                <div><Button size="sm" onclick={callId ? unlink : () => find()}>{callId ? 'Search without a call' : 'Try again'}</Button></div>
            {:else if busy}
                <p class="text-sm text-dim">Finding patients…</p>
            {:else if website && !searched}
                <p class="text-sm text-dim">Search by name or citizen ID to open a patient file.</p>
            {:else}
                {#each rows as row (row.id)}
                    <div class="row">
                        <button class="flex min-w-0 flex-1 items-center gap-3 text-left" onclick={() => select(row.id)}>
                            <Avatar name={row.name} size={36} />
                            <span class="min-w-0 flex-1 break-words">
                                <span class="text-[15px] font-semibold">{row.name}</span>
                                <span class="sub"><span>{row.id}</span><span>{row.dob ? 'Born ' + row.dob : 'Date of birth unknown'}</span></span>
                            </span>
                            {#if row.distance != null}<span class="text-sm text-muted">{row.distance} m</span>{/if}
                            <Icon name="right" size={14} class="text-dim" />
                        </button>
                        {#if can('medical.treat')}
                            <Button size="sm" variant="subtle" onclick={() => select(row.id, true)}><Icon name="plus" size={14} /> Treatment</Button>
                        {/if}
                    </div>
                {:else}
                    <p class="text-sm text-dim">{searched ? 'No matching patients. Try a name or citizen ID.' : 'No patients within 5 m. Search by name or citizen ID to open a file.'}</p>
                {/each}
            {/if}
        </Card>
    </div>
{:else if clinical && view === 'icu' && can('medical.icu')}
    <IcuBoard {tab} {navigation} bind:currentPage={icuPage} select={(id) => { run = null; select(id) }} patients={() => show('patients')} />
{:else if clinical && view === 'beds' && can('medical.beds')}
    <Beds {tab} {navigation} select={(id) => { run = null; select(id) }} />
{:else if clinical && view === 'figures' && can('medical.stats')}
    <Figures {navigation} />
{:else if legal && (!clinical || view === 'orders')}
    <Legal {params} {tab} {navigation} />
{:else}
    <div class="page">
        <header class="card head"><h1>Medical</h1>{@render navigation()}</header>
        <p class="text-sm text-muted">Go on duty with a medical service, police or DOJ to use this page.</p>
    </div>
{/if}
