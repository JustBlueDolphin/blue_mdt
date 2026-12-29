<script>
    // The court calendar: one week of hearings by day, plus a list of hearings someone missed.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { throttledReload } from '$lib/reload.js'
    import { call, onPush } from '$lib/api.js'
    import { date, dateTime, time } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Schedule from './Schedule.svelte'
    import { HEARING_STATUS, addDays, canCourt, fail, hearingKind, monday } from './util.js'

    // Times show in this computer's time zone; the label says which.
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    let week = $state(monday(Date.now()))
    let mine = $state(false)
    let rows = $state(null)
    let error = $state(null)
    let view = $state('week')
    let scheduling = $state(null)
    let table = $state()

    const days = $derived(Array.from({ length: 8 }, (_, i) => addDays(week, i)))
    const today = Math.floor(new Date().setHours(0, 0, 0, 0) / 1000)
    const byDay = $derived(days.slice(0, 7).map((d, i) => (rows ?? []).filter((h) => h.startsAt >= d && h.startsAt < days[i + 1])))

    let request = 0
    async function loadWeek() {
        const current = ++request
        rows = null
        error = null
        try {
            const result = await call('courts.hearings', { from: week, to: days[7], mine })
            if (current === request) rows = result.rows
        } catch (err) {
            if (current !== request) return
            error = err
            rows = []
        }
    }

    $effect(() => {
        week
        mine
        if (view === 'week') loadWeek()
    })
    $effect(() => {
        const reload = throttledReload(() => (view === 'week' ? loadWeek() : table?.reload()))
        const off = onPush('hearings.changed', reload)
        return () => { off(); reload.cancel() }
    })

    const missedColumns = [
        { key: 'title', label: 'Hearing' },
        { key: 'startsAt', label: 'When', width: '170px' },
        { key: 'status', label: 'Status', width: '130px' },
    ]
    const loadMissed = ({ page, perPage }) => call('courts.hearings', { page, perPage, status: 'missed', mine }).catch((err) => (fail(err), { rows: [], total: 0 }))
</script>

<div class="page">
    <div class="card head">
        <h1 class="flex-1">Court calendar</h1>
        <div class="flex flex-wrap items-center gap-2">
            <Chips options={[{ value: 'week', label: 'Week' }, { value: 'missed', label: 'Missed' }]} all={null} value={view} onchange={(v) => view = v} />
            <label class="label flex items-center gap-2">Only mine <Toggle checked={mine} onchange={(v) => (mine = v)} /></label>
            {#if canCourt('hearings.create')}<Button onclick={() => (scheduling = {})}><Icon name="plus" size={16} /> Hearing</Button>{/if}
        </div>
    </div>

    {#if view === 'week'}
        <div class="flex flex-wrap items-center gap-2">
            <Button size="sm" variant="subtle" onclick={() => (week = addDays(week, -7))}><Icon name="left" size={14} /> Previous</Button>
            <Button size="sm" variant="subtle" onclick={() => (week = monday(Date.now()))}>This week</Button>
            <Button size="sm" variant="subtle" onclick={() => (week = addDays(week, 7))}>Next <Icon name="right" size={14} /></Button>
            <span class="sub"><span>{date(week)} – {date(days[6])}</span><span>{zone}</span></span>
        </div>

        {#if error}
            <p class="text-sm text-danger">Could not load the calendar. <button class="underline" onclick={loadWeek}>Try again</button></p>
        {:else if rows === null}
            <p class="text-sm text-dim">Loading…</p>
        {:else}
            <div class="card week grid min-h-0 flex-1 grid-cols-7 overflow-y-auto p-1">
                {#each days.slice(0, 7) as d, i (d)}
                    <section class="min-w-0 px-3 py-2">
                        <div class="mb-3 flex items-center justify-between gap-1">
                            <h2 class="text-sm font-semibold" class:text-accent-light={d === today}>{new Date(d * 1000).toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric' })}</h2>
                            {#if canCourt('hearings.create')}<button class="p-1 text-dim hover:text-text" aria-label="Schedule on {date(d)}" onclick={() => (scheduling = { startsAt: addDays(d, 0, 10) })}><Icon name="plus" size={14} /></button>{/if}
                        </div>
                        {#each byDay[i] as h (h.id)}
                            <button class="part flex w-full flex-col items-start gap-1 break-words py-2 text-left text-[13px] hover:text-accent-light" onclick={() => open('hearing', { id: h.id })}>
                                <Badge status={HEARING_STATUS[h.status]} />
                                <span class="font-semibold">{time(h.startsAt)}</span>
                                <span class="max-w-full font-semibold">{h.title}</span>
                                <span class="max-w-full text-muted">{hearingKind(h.kind)}</span>
                                {#if h.courtroom}<span class="max-w-full text-dim">{h.courtroom}</span>{/if}
                                {#if h.judge}<span class="max-w-full text-dim">{h.judge}</span>{/if}
                            </button>
                        {:else}<p class="text-[13px] text-dim">No hearings</p>{/each}
                    </section>
                {/each}
            </div>
        {/if}
    {:else}
        <p class="text-sm text-muted">Hearings marked missed, or where a party was marked as not attending.</p>
        <DataTable bind:this={table} columns={missedColumns} load={loadMissed} key={`missed:${mine}`} onrowclick={(row) => open('hearing', { id: row.id })} empty="Nobody has missed a hearing.">
            {#snippet cell(row, column)}
                {#if column.key === 'title'}
                    <p class="text-[15px] font-semibold">{row.title}</p>
                    <p class="sub"><span>{hearingKind(row.kind)}</span>{#if row.caseNo}<span>{row.caseNo}</span>{/if}</p>
                {:else if column.key === 'startsAt'}
                    <span class="text-sm">{dateTime(row.startsAt)}</span>
                {:else if column.key === 'status'}
                    <Badge status={HEARING_STATUS[row.status]} />
                {/if}
            {/snippet}
        </DataTable>
    {/if}
</div>

{#if scheduling}<Schedule startsAt={scheduling.startsAt} onclose={() => (scheduling = null)} />{/if}


<style>
    .week section + section { border-left: 1px solid var(--line); }
    :global(.narrow) .week { grid-template-columns: minmax(0, 1fr); }
    :global(.narrow) .week section + section { border-left: none; border-top: 1px solid var(--line); }
</style>
