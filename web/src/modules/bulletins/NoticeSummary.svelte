<script>
    import { getContext } from 'svelte'
    import { call, onPush } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { open } from '$lib/router.svelte.js'
    import { department, session } from '$lib/session.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { noticeError } from './notice.js'

    const gate = getContext('noticeGate')
    let result = $state.raw(null)
    let problem = $state('')

    $effect(() => {
        const generation = session.generation
        result = null
        problem = ''
        if (gate?.locked) return
        let request = 0
        async function load() {
            const id = ++request
            try {
                const next = await call('bulletins.notices.list', { filter: 'unread', perPage: 3 })
                if (request === id && session.generation === generation) { result = next; problem = '' }
            } catch (err) {
                if (request === id) { result = null; problem = noticeError(err) }
            }
        }
        load()
        const reload = throttledReload(load, 250)
        const off = ['bulletins.noticesChanged', 'bulletins.myNotices'].map(name => onPush(name, reload))
        const timer = setInterval(load, 30000)
        return () => { request++; clearInterval(timer); reload.cancel(); off.forEach(stop => stop()) }
    })
</script>

<Card title="Notices" count={result?.total ?? null}>
    {#snippet actions()}
        <button class="text-sm font-semibold text-muted hover:text-text" onclick={() => open('notices')}>View all</button>
    {/snippet}
    {#each result?.rows ?? [] as row (row.id)}
        <button class="row" onclick={() => open('notice', { id: row.id })}>
            <Icon name="bell" size={16} class="shrink-0 text-dim" />
            <span class="min-w-0 flex-1">
                <span class="block truncate text-sm font-semibold">{row.title}</span>
                <span class="block truncate text-[13px] text-muted">{department(row.department)?.short} · {ago(row.at)}</span>
            </span>
            {#if row.blocking}<span class="text-sm font-semibold" style:color="var(--tone-amber)">Required</span>{/if}
        </button>
    {:else}
        <p class="text-sm text-dim">{problem || (result ? 'No unread notices.' : 'Checking notices…')}</p>
    {/each}
</Card>
