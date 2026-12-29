<script>
    // The public docket: public hearings over the next days. Civilian portal only.
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { HEARING_STATUS, hearingKind } from './util.js'

    const DAY = 86400
    let from = $state(Math.floor(Date.now() / 1000) - 3600)
    let query = $state('')
    let table = $state()
    let notices = $state([]), noticeError = $state(''), marking = $state(null)
    let request = 0

    async function refreshNotices() {
        const ticket = ++request
        try {
            const rows = await call('courts.myNotices', {})
            if (ticket !== request) return
            notices = Array.isArray(rows) ? rows : []
            noticeError = ''
        } catch (err) {
            if (ticket === request) noticeError = errorText(err)
        }
    }
    $effect(() => {
        refreshNotices()
        return onPush('courts.noticesChanged', refreshNotices)
    })

    async function read(id) {
        if (marking != null) return
        marking = id
        try {
            await call('courts.readNotice', { id })
            await refreshNotices()
        } catch (err) { noticeError = errorText(err) }
        finally { marking = null }
    }

    const columns = [
        { key: 'startsAt', label: 'When', width: '170px' },
        { key: 'title', label: 'Hearing' },
        { key: 'courtroom', label: 'Courtroom', width: '150px' },
        { key: 'judge', label: 'Judge', width: '170px' },
        { key: 'status', label: 'Status', width: '120px' },
    ]

    const load = ({ page, perPage }) => call('courts.publicDocket', { page, perPage, from, days: 14, query })
</script>

<div class="page">
    <div class="card head">
        <div class="flex-1">
            <h1 class="flex-1">Court docket</h1>
            <p class="mt-1 text-sm text-muted">Public hearings from {dateTime(from)} for two weeks.</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
            <Button size="sm" variant="subtle" onclick={() => (from -= 14 * DAY)}>Earlier</Button>
            <Button size="sm" variant="subtle" onclick={() => (from = Math.floor(Date.now() / 1000) - 3600)}>Now</Button>
            <Button size="sm" variant="subtle" onclick={() => (from += 14 * DAY)}>Later</Button>
            <SearchInput bind:value={query} placeholder="Case, title or courtroom" class="w-64" onsearch={() => table?.reload(1)} />
        </div>
    </div>

    {#if notices.length || noticeError}
        <section class="card p-3" aria-label="Your hearing notices">
            <h2 class="heading text-base">Your unread hearing notices</h2>
            {#if noticeError}
                <p class="text-sm text-danger">{noticeError} <button class="underline" onclick={refreshNotices}>Try again</button></p>
            {/if}
            {#each notices.slice(0, 5) as n (n.id)}
                <div class="flex items-center gap-3 py-1">
                    <span class="flex-1">{n.title}</span>
                    <Button size="sm" variant="subtle" disabled={marking != null} onclick={() => read(n.id)}>Mark read</Button>
                </div>
            {/each}
            {#if notices.length > 5}<p class="text-sm text-muted">Mark notices read to see older ones.</p>{/if}
        </section>
    {/if}

    <DataTable bind:this={table} {columns} {load} key={String(from)} perPage={50} onrowclick={(row) => open('hearing', { id: row.id })} empty="No public hearings in these two weeks.">
        {#snippet cell(row, column)}
            {#if column.key === 'startsAt'}
                <span class="text-sm">{dateTime(row.startsAt)}</span>
            {:else if column.key === 'title'}
                <p class="text-[15px] font-semibold">{row.title}</p>
                <p class="sub"><span>{hearingKind(row.kind)}</span>{#if row.caseNo}<span>{row.caseNo}</span>{/if}</p>
            {:else if column.key === 'courtroom'}
                <span class="text-sm">{row.courtroom || 'Not set'}</span>
            {:else if column.key === 'judge'}
                <span class="text-sm">{row.judge ?? 'Not set'}</span>
            {:else if column.key === 'status'}
                <Badge status={HEARING_STATUS[row.status]} />
            {/if}
        {/snippet}
    </DataTable>
</div>
