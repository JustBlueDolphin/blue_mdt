<script>
    import { getContext } from 'svelte'
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { open, router } from '$lib/router.svelte.js'
    import { department, session } from '$lib/session.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import NoticeComposer from './NoticeComposer.svelte'
    import { noticeError, statusOf } from './notice.js'

    let { tab } = $props()
    const gate = getContext('noticeGate')
    const visible = $derived(router.active === tab.key)
    let homes = $state.raw([])
    let filter = $state('active')
    let query = $state('')
    let composing = $state(false)
    let problem = $state('')
    let table = $state()

    const filters = $derived([
        { value: 'active', label: 'For me' },
        { value: 'unread', label: 'Unread' },
        { value: 'acknowledged', label: 'Acknowledged' },
        ...(homes.length ? [{ value: 'managed', label: 'Manage' }, { value: 'archive', label: 'Archive' }] : []),
    ])
    const columns = $derived([
        { key: 'title', label: 'Notice' },
        ...(router.dock ? [] : [
            { key: 'audience', label: 'Audience', width: '200px' },
            { key: 'publisher', label: 'Published', width: '200px' },
            { key: 'expires', label: 'Expires', width: '180px' },
        ]),
    ])
    const empty = $derived(query ? 'No notices match this title.' : ({
        active: 'No active notices for you.', unread: 'You’re up to date.', acknowledged: 'No active notices acknowledged yet.',
        managed: 'No active notices in your department.', archive: 'No expired or withdrawn notices.',
    })[filter])
    const load = ({ page, perPage }) => call('bulletins.notices.list', { page, perPage, filter, query })

    $effect(() => {
        const generation = session.generation
        homes = []
        problem = ''
        composing = false
        if (!visible) return
        let current = true
        call('bulletins.notices.meta').then(result => {
            if (!current || generation !== session.generation) return
            homes = Array.isArray(result.homes) ? result.homes : []
            if (!homes.length && ['managed', 'archive'].includes(filter)) filter = 'active'
        }).catch(err => { if (current) problem = noticeError(err) })
        const reload = throttledReload(() => table?.reload(), 200)
        const stops = ['bulletins.noticesChanged', 'bulletins.myNotices'].map(name => onPush(name, reload))
        const timer = setInterval(reload, 30000)
        return () => { current = false; clearInterval(timer); reload.cancel(); stops.forEach(stop => stop()) }
    })

    function published(row) {
        composing = false
        open('notice', { id: row.id })
    }
</script>

<div data-mdt-list class="page">
    <header class="card head">
        <h1 class="flex-1">Notices</h1>
        <SearchInput bind:value={query} placeholder="Search notice titles" class="w-64 max-w-full" delay={200} onsearch={() => table?.reload(1)} />
        {#if homes.length}
            <Button onclick={() => composing = true}><Icon name="plus" size={16} /> New notice</Button>
        {/if}
        <div class="flex w-full flex-wrap items-center gap-3">
            <Chips options={filters} all={null} value={filter} onchange={value => filter = value} />
            {#if filter === 'managed'}<p class="text-sm text-muted">All active notices in departments you manage, including other roles.</p>{/if}
            {#if filter === 'archive'}<p class="text-sm text-muted">Expired and withdrawn notices with their receipts.</p>{/if}
        </div>
    </header>
    {#if problem}<p role="alert" class="text-sm text-danger">{problem}</p>{/if}
    {#if visible && !gate?.locked}
        {#key session.generation}
            <DataTable bind:this={table} {columns} {load} {empty} key={filter} perPage={20} onrowclick={row => open('notice', { id: row.id })}>
                {#snippet cell(row, column)}
                    {#if column.key === 'title'}
                        <p class="flex flex-wrap items-center gap-2 text-[15px]">
                            <span class="wrap-anywhere" class:font-bold={row.recipient && !row.readAt} class:font-semibold={row.readAt || !row.recipient}>{row.title}</span>
                            <Badge status={statusOf(row)} />
                        </p>
                        <p class="sub"><span>Version {row.version}</span>{#if row.blocking}<span>Blocking notice</span>{/if}</p>
                        {#if router.dock}
                            <p class="sub"><Dept of={department(row.department)} /><span>{row.roleName || 'All staff'}</span><span>{dateTime(row.at)}</span></p>
                        {/if}
                    {:else if column.key === 'audience'}
                        <Dept of={department(row.department)} />
                        <p class="sub wrap-anywhere">{row.roleName || 'All staff'}</p>
                    {:else if column.key === 'publisher'}
                        <p class="wrap-anywhere">{row.publishedName}</p><p class="sub">{dateTime(row.at)}</p>
                    {:else}
                        <span class="text-muted">{row.expiresAt ? dateTime(row.expiresAt) : 'Never'}</span>
                    {/if}
                {/snippet}
            </DataTable>
        {/key}
    {/if}
</div>

{#if composing && visible && homes.length}
    <NoticeComposer {homes} onclose={() => composing = false} onpublished={published} />
{/if}
