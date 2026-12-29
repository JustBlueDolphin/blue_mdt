<script>
    // The penal code in force (or the changes scheduled to take effect), searchable, filtered by class.
    // Public data: the same page runs in the MDT and in the civilian portal.
    import { Button } from '$kit'
    import { throttledReload } from '$lib/reload.js'
    import { call, onPush } from '$lib/api.js'
    import { dateTime, quantity } from '$lib/format.js'
    import { open, router } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import { focus } from './focus.svelte.js'
    import { CLASSES, classOf, money, say } from './util.js'

    let { tab, narrow = false } = $props()
    let query = $state('')
    let cls = $state(null)
    let scope = $state('current')
    let counts = $state({})
    let table = $state()
    let selected = $state(null)
    let selectError = $state(null)

    const scopes = [{ value: 'current', label: 'In force' }, { value: 'upcoming', label: 'Upcoming' }]
    const classes = $derived(CLASSES.map(({ value, label }) => ({ value, label: `${label} (${counts[value] ?? 0})` })))
    const columns = $derived(narrow ? [{ key: 'title', label: 'Offence' }] : [
        { key: 'code', label: 'Code', width: '110px' },
        { key: 'title', label: 'Offence' },
        { key: 'class', label: 'Class', width: '150px' },
        { key: 'fine', label: 'Fine', width: '110px', align: 'right' },
        { key: 'jail', label: 'Months', width: '90px', align: 'right' },
        { key: 'points', label: 'Points', width: '95px', align: 'right' },
    ])

    let listRequest = 0
    let detailRequest = 0
    function select(row) {
        detailRequest++
        selectError = null
        selected = row
    }

    const load = async ({ page, perPage }) => {
        const request = ++listRequest
        const result = await call('legislation.charges', { page, perPage, query, class: cls, scope })
        if (request === listRequest) counts = result.counts ?? {}
        return result
    }

    const total = $derived(Object.values(counts).reduce((sum, n) => sum + n, 0))

    // A chip that opened this page names a charge: show it, whether it is still in force or not.
    $effect(() => {
        const id = focus.charge
        if (!id) return
        focus.charge = null
        select(null)
        const request = detailRequest
        call('legislation.charge', { id })
            .then((row) => { if (request === detailRequest) selected = row })
            .catch((err) => { if (request === detailRequest) selectError = say(err) })
    })

    $effect(() => {
        const reload = throttledReload(() => table?.reload())
        // penalcode.changed carries no id: it reaches readers denied the law, and the portal.
        const offs = [onPush('laws.changed', reload), onPush('penalcode.changed', reload)]
        return () => { offs.forEach((off) => off()); reload.cancel() }
    })
</script>

{#snippet details()}
    {#if selected}
        <div>
            <p class="text-[15px] font-semibold wrap-anywhere">{selected.title}</p>
            <div class="sub">
                <Badge status={classOf(selected.class)} />
                <span>In force from {dateTime(selected.effectiveAt)}</span>
                {#if selected.repealedAt}<span>Until {dateTime(selected.repealedAt)}</span>{/if}
            </div>
        </div>
        <dl class="values grid-cols-3! py-2 tabular-nums">
            <div><dt>Fine</dt><dd>{money(selected.fine)}</dd></div>
            <div><dt>Months</dt><dd>{selected.jail ?? 0}</dd></div>
            <div><dt>Points</dt><dd>{selected.points ?? 0}</dd></div>
        </dl>
        {#if selected.description}<p class="text-sm wrap-anywhere whitespace-pre-wrap">{selected.description}</p>{/if}
        {#if selected.lawId}
            <button class="row" onclick={() => { if (open('law', { id: selected.lawId }) && narrow) select(null) }}>
                <span class="min-w-0 flex-1 text-sm font-semibold wrap-anywhere">{selected.lawTitle ?? 'Law'}</span>
                <span class="text-[13px] text-muted">Version {selected.version}</span>
            </button>
        {/if}
    {/if}
{/snippet}

<div class="page">
    <header class="card head">
        <h1 class="flex-1 whitespace-nowrap">Penal code</h1>
        <SearchInput bind:value={query} placeholder="Code, offence or wording" class="w-80 max-w-[62%]" autofocus delay={150}
            onsearch={() => { select(null); table?.reload(1) }} />
        <div class="flex w-full flex-wrap gap-3">
            <Chips options={classes} all={`All (${total})`} value={cls} onchange={(v) => { select(null); cls = v }} />
            <Chips options={scopes} value={scope} all={null} onchange={(v) => { select(null); scope = v }} />
        </div>
    </header>

    {#if selectError}<p class="text-sm text-danger">{selectError}</p>{/if}
    <div class="flex min-h-0 flex-1 gap-4">
        <DataTable bind:this={table} {columns} {load} key={`${cls}:${scope}`} perPage={50} onrowclick={select}
            class="[&_td]:py-2 [&_th:last-child]:pr-8"
            empty={query || cls ? 'No charges match. Try another search or class.' : scope === 'current' ? 'No charges are in force.' : 'No changes are scheduled.'}>
            {#snippet cell(row, column)}
                {#if column.key === 'code'}
                    <span class="font-semibold text-muted tabular-nums wrap-anywhere">{row.code}</span>
                {:else if column.key === 'title'}
                    <p class="text-[15px] font-semibold wrap-anywhere">{row.title}</p>
                    {#if narrow}
                        <p class="sub"><span class="font-semibold text-muted wrap-anywhere">{row.code}</span><Badge status={classOf(row.class)} /></p>
                        <p class="sub tabular-nums">
                            <span>{money(row.fine)}</span>
                            <span>{quantity(row.jail, 'month')}</span>
                            <span>{quantity(row.points, 'point')}</span>
                        </p>
                    {/if}
                    {#if row.repealedAt}<p class="sub">Repealed from {dateTime(row.repealedAt)}</p>{/if}
                    {#if scope === 'upcoming'}<p class="sub">In force from {dateTime(row.effectiveAt)}</p>{/if}
                {:else if column.key === 'class'}
                    <Badge status={classOf(row.class)} />
                {:else if column.key === 'fine'}
                    <span class="font-semibold tabular-nums">{money(row.fine)}</span>
                {:else}
                    <span class="tabular-nums">{row[column.key] ?? 0}</span>
                {/if}
            {/snippet}
        </DataTable>
        {#if selected && !narrow}
            <aside class="w-[30%] max-w-md overflow-y-auto">
                {#key selected.id}
                    <Card title={selected.code}>
                        {#snippet actions()}<Button size="sm" variant="subtle" onclick={() => select(null)}>Close</Button>{/snippet}
                        {@render details()}
                    </Card>
                {/key}
            </aside>
        {/if}
    </div>
</div>

{#if selected && narrow && router.active === tab.key}
    <Modal title={selected.code} draftKey={false} onclose={() => select(null)}>
        {@render details()}
    </Modal>
{/if}
