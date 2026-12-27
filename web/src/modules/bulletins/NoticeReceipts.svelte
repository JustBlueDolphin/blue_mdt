<script>
    import { call, onPush } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { session } from '$lib/session.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import { isActive, noticeError, receiptKey } from './notice.js'

    let { notice } = $props()
    let filter = $state('all')
    let page = $state(1)
    let result = $state.raw(null)
    let problem = $state('')
    const options = $derived([
        { value: 'all', label: 'All' },
        { value: 'unread', label: 'Unread' },
        { value: 'read', label: 'Read' },
        ...(notice.blocking ? [
            { value: 'pending', label: isActive(notice) ? 'Awaiting' : 'Unacknowledged' },
            { value: 'acknowledged', label: 'Acknowledged' },
        ] : []),
    ])

    $effect(() => {
        const generation = session.generation
        const args = { ...receiptKey(notice), page, filter, perPage: 20 }
        let request = 0
        result = null
        problem = ''
        async function load() {
            const id = ++request
            try {
                const data = await call('bulletins.notices.receipts', args)
                if (request !== id || session.generation !== generation) return
                if (args.page > 1 && !data.rows?.length) { page--; return }
                result = data
                problem = ''
            } catch (err) {
                if (id === request) { result = null; problem = noticeError(err) }
            }
        }
        load()
        const refresh = throttledReload(load, 500)
        const off = onPush('bulletins.noticeReceipts', refresh)
        return () => { request++; refresh.cancel(); off() }
    })
</script>

<Card title={'Receipts · Version ' + notice.version}>
    {#if result}
        <p class="flex flex-wrap gap-x-4 gap-y-1 text-sm font-semibold" aria-live="polite">
            <span>{result.members} on roster</span>
            <span>{result.read} read</span>
            <span>{result.unread} unread</span>
            {#if notice.blocking}
                <span style:color="var(--tone-green)">{result.acknowledged} acknowledged</span>
                <span style:color="var(--tone-amber)">{result.pending} {isActive(notice) ? 'awaiting' : 'unacknowledged'}</span>
            {/if}
        </p>
    {/if}
    <p class="text-[13px] text-muted">The roster reflects today’s assignments. Earlier readers keep their receipts when they leave the audience.</p>
    <div class="flex"><Chips {options} all={null} value={filter} onchange={value => { filter = value; page = 1 }} /></div>
    {#if problem}
        <p role="alert" class="text-sm text-danger">{problem}</p>
    {:else if result}
        {#each result.rows ?? [] as person (person.citizenid)}
            <div class="row flex-wrap gap-x-4">
                <div class="min-w-0 flex-1 basis-36">
                    <p class="wrap-anywhere text-sm font-semibold">{person.name}</p>
                    <p class="sub wrap-anywhere">
                        {#if person.callsign}<span>{person.callsign}</span>{/if}
                        <span>{person.citizenid}</span>{#if !person.member}<span>Former recipient</span>{/if}
                    </p>
                </div>
                <div class="text-[13px] text-muted">
                    <p>{person.readAt ? 'Read ' + dateTime(person.readAt) : 'Unread'}</p>
                    {#if person.acknowledgedAt}
                        <p style:color="var(--tone-green)">Acknowledged {dateTime(person.acknowledgedAt)}</p>
                    {:else if notice.blocking && person.readAt}
                        <p>{isActive(notice) && person.member ? 'Awaiting acknowledgement' : 'No acknowledgement'}</p>
                    {/if}
                </div>
            </div>
        {:else}
            <p class="text-sm text-dim">No matching staff for this version.</p>
        {/each}
        {#if result.total > result.perPage}
            <Pagination {page} perPage={result.perPage} total={result.total} onchange={value => page = value} />
        {/if}
    {:else}
        <p class="text-sm text-dim">Loading receipts…</p>
    {/if}
</Card>
