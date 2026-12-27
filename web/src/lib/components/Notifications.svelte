<script>
    import { call, onPush } from '../api.js'
    import { ago } from '../format.js'
    import { openLink } from '../router.svelte.js'
    import { session } from '../session.svelte.js'
    import { toast } from '../ui.svelte.js'
    import Icon from './Icon.svelte'

    let open = $state(false)
    let rows = $state([])

    $effect(() =>
        onPush('notifications.new', (n) => {
            session.unread++
            rows = [{ ...n, seen: false }, ...rows]
            toast(n.title)
        }),
    )

    $effect(() => onPush('notifications.changed', async () => {
        const result = await call('notifications.list', { perPage: 20 }).catch(() => null)
        if (result) { rows = result.rows; session.unread = result.unread }
    }))
    $effect(() => { session.generation; rows = [] })

    async function toggle() {
        open = !open
        if (!open) return
        const result = await call('notifications.list', { perPage: 20 }).catch(() => null)
        if (result) {
            rows = result.rows
            session.unread = result.unread
        }
    }

    async function read(n) {
        if (!n.seen) {
            n.seen = true
            session.unread = Math.max(0, session.unread - 1)
            call('notifications.read', { id: n.id }).catch(() => {})
        }
        if (n.link) {
            openLink(n.link)
            open = false
        }
    }

    function readAll() {
        rows.forEach((n) => (n.seen = true))
        session.unread = 0
        call('notifications.read', {}).catch(() => {})
    }
</script>

<div class="relative">
    <button class="top-button" aria-label="Notifications" title="Notifications" aria-expanded={open} onclick={toggle}>
        <Icon name="bell" size={20} />
        {#if session.unread > 0}
            <span class="absolute top-0 right-0 grid h-4 min-w-4 place-items-center rounded-full bg-[#d6394a] px-1 text-[11px] font-bold text-white">{session.unread > 99 ? '99+' : session.unread}</span>
        {/if}
    </button>
    {#if open}
        <div class="absolute top-0 right-full z-30 mr-2 flex max-h-[460px] w-88 flex-col bg-window p-2">
            <div class="flex items-center justify-between px-2 pt-1 pb-3">
                <h2 class="heading text-base">Notifications</h2>
                <button class="label hover:text-text" onclick={readAll}>Mark all read</button>
            </div>
            <div class="flex flex-col gap-1.5 overflow-y-auto">
                {#each rows as n (n.id)}
                    <button class="flex w-full shrink-0 flex-col gap-0.5 rounded-box-sm bg-well px-3 py-2 text-left hover:bg-well-hover" class:opacity-60={n.seen} onclick={() => read(n)}>
                        <span class="text-sm font-semibold text-text">{n.title}</span>
                        {#if n.body}<span class="text-xs text-muted">{n.body}</span>{/if}
                        <span class="text-xs text-dim">{ago(n.at)}</span>
                    </button>
                {:else}
                    <p class="p-3 text-xs text-dim">Nothing new.</p>
                {/each}
            </div>
        </div>
    {/if}
</div>
