<script>
    import { dateTime } from '$lib/format.js'
    import { department } from '$lib/session.svelte.js'
    import Dept from '$lib/components/Dept.svelte'

    let { notice } = $props()
</script>

<div class="flex min-w-0 flex-col gap-3">
    <div class="facts">
        <Dept of={department(notice.department)} />
        <span>{notice.roleName || 'All staff'}</span>
        <span>Version {notice.version}</span>
    </div>
    <div>
        <h2 class="wrap-anywhere text-xl font-bold text-text">{notice.title}</h2>
        <p class="sub wrap-anywhere">{notice.publishedName} · {dateTime(notice.at)}</p>
    </div>
    <p class="whitespace-pre-wrap wrap-anywhere text-base leading-7 text-text">{notice.body}</p>
    {#if notice.expiresAt}
        <p class="text-sm text-muted">{notice.expired ? 'Expired' : 'Expires'} {dateTime(notice.expiresAt)}</p>
    {/if}
</div>
