<script>
    import { getContext, untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { open, router, setTitle } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { confirm, toast, ui } from '$lib/ui.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { isActive, markNotice, noticeError, receiptKey, statusOf } from './notice.js'
    import NoticeComposer from './NoticeComposer.svelte'
    import NoticeContent from './NoticeContent.svelte'
    import NoticeReceipts from './NoticeReceipts.svelte'

    let { params, tab } = $props()
    const gate = getContext('noticeGate')
    const visible = $derived(router.active === tab.key && !gate?.locked)
    let notice = $state.raw(null)
    let homes = $state.raw([])
    let selected = $state(null)
    let latest = $state(0)
    let editing = $state.raw(null)
    let problem = $state('')
    let receiptError = $state('')
    let busy = $state(false)
    let request = 0
    const current = $derived(notice && !notice.supersededAt)
    const maySign = $derived(notice && notice.recipient && isActive(notice) && notice.blocking && !notice.acknowledgedAt)

    async function load() {
        const id = ++request
        const generation = session.generation
        const version = selected
        problem = ''
        receiptError = ''
        notice = null
        homes = []
        try {
            const row = await call('bulletins.notices.get', version == null ? { id: params.id } : { id: params.id, version })
            if (id !== request || generation !== session.generation) return
            notice = row
            if (!row.supersededAt) latest = row.version
            setTitle(tab.key, row.title, 'Notice · Version ' + row.version)
            if (row.can.edit) {
                const meta = await call('bulletins.notices.meta')
                if (request === id && generation === session.generation) homes = Array.isArray(meta.homes) ? meta.homes : []
            }
        } catch (err) {
            if (id !== request || generation !== session.generation) return
            notice = null
            setTitle(tab.key, 'Notice')
            problem = noticeError(err)
        }
    }

    $effect(() => {
        session.generation
        params.id
        editing = null
        latest = 0
        selected = null
        untrack(() => setTitle(tab.key, 'Notice'))
    })

    $effect(() => {
        session.generation
        params.id
        selected
        notice = null
        homes = []
        if (!visible) {
            // A change to the audience can also revoke a hidden tab's title.
            return onPush('bulletins.noticesChanged', () => setTitle(tab.key, 'Notice'))
        }
        load()
        const off = onPush('bulletins.noticesChanged', () => {
            if (!editing && !busy) load()
        })
        return () => { request++; off() }
    })

    $effect(() => {
        if (!visible || !notice?.expiresAt || !isActive(notice)) return
        const timer = setTimeout(load, Math.min(2147483647, Math.max(1000, notice.expiresAt * 1000 - Date.now() + 250)))
        return () => clearTimeout(timer)
    })

    async function receive(row, action) {
        if (busy || !visible || row !== notice) return
        const generation = session.generation
        busy = true
        receiptError = ''
        try {
            const receipt = await markNotice(action, row)
            if (generation !== session.generation || row !== notice) return
            notice = { ...row, ...receipt }
            if (action === 'acknowledge') toast('Notice acknowledged', 'success')
        } catch (err) {
            if (generation !== session.generation || row !== notice) return
            if (['restricted', 'version_changed', 'notice_closed'].includes(err?.code)) load()
            else receiptError = noticeError(err)
        } finally { busy = false }
    }

    // Restoring a hidden tab, reviewing an old version or viewing a notice solely
    // as its manager must not put a read receipt on the roster.
    $effect(() => {
        const row = notice
        if (!visible || !row?.recipient || !isActive(row) || row.readAt || ui.dialogs || receiptError) return
        let timer
        function queue() {
            clearTimeout(timer)
            if (!document.hidden) timer = setTimeout(() => receive(row, 'read'), 650)
        }
        queue()
        document.addEventListener('visibilitychange', queue)
        return () => { clearTimeout(timer); document.removeEventListener('visibilitychange', queue) }
    })

    async function withdraw(row) {
        const generation = session.generation
        const ok = await confirm({ title: 'Withdraw this notice?', body: 'It will stop appearing for staff immediately. Its versions and receipts will stay in the archive.', confirm: 'Withdraw', danger: true })
        if (!ok || generation !== session.generation || row !== notice || !visible) return
        busy = true
        try {
            await call('bulletins.notices.withdraw', receiptKey(row))
            if (generation !== session.generation) return
            toast('Notice withdrawn', 'success')
            await load()
        } catch (err) {
            toast(noticeError(err), 'error')
            await load()
        } finally { busy = false }
    }

    function published() {
        editing = null
        load()
    }
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Notice</h1>
        <Button variant="subtle" onclick={() => open('notices')}><Icon name="bell" size={16} /> All notices</Button>
        {#if current && notice.can.edit && homes.length}
            {#if isActive(notice)}
                <Button variant="danger" disabled={busy} onclick={() => withdraw(notice)}>Withdraw</Button>
            {/if}
            <Button disabled={busy} onclick={() => editing = { previous: notice, homes }}><Icon name="edit" size={16} /> New version</Button>
        {/if}
    </header>
    {#if problem}
        <p role="alert" class="text-sm text-danger">{problem}</p>
        <div><Button onclick={() => selected ? selected = null : load()}>Try again</Button></div>
    {:else if notice}
        <div class="cols">
            <div class="wide">
                <article class="card gap-4 p-5">
                    <div class="flex flex-wrap items-center gap-3">
                        <Badge status={statusOf(notice)} />
                        <span class="text-sm text-muted">{notice.blocking ? 'Blocking notice' : 'Information only'}</span>
                        {#if notice.withdrawnAt}<span class="text-sm text-muted">Withdrawn {dateTime(notice.withdrawnAt)}</span>{/if}
                    </div>
                    <NoticeContent {notice} />
                    {#if notice.recipient && (notice.readAt || maySign || receiptError)}
                        <div class="flex flex-wrap items-center gap-3 border-t border-line pt-4 text-sm">
                            {#if notice.readAt}<span class="text-muted">Read {dateTime(notice.readAt)}</span>{/if}
                            {#if notice.acknowledgedAt}
                                <span style:color="var(--tone-green)">Acknowledged {dateTime(notice.acknowledgedAt)}</span>
                            {:else if maySign}
                                <Button disabled={busy || !notice.readAt} onclick={() => receive(notice, 'acknowledge')}>Acknowledge</Button>
                            {/if}
                            {#if receiptError}
                                <p class="text-danger" role="alert">{receiptError}</p>
                                <Button variant="subtle" disabled={busy} onclick={load}>Try again</Button>
                            {/if}
                        </div>
                    {/if}
                </article>
            </div>
            <div>
                {#if notice.can.track}
                    {#if latest > 1}
                        <Card title="Version history">
                            <div class="flex flex-wrap items-center justify-between gap-2">
                                <Button variant="subtle" size="sm" disabled={notice.version <= 1} onclick={() => selected = notice.version - 1}>
                                    <Icon name="left" size={15} /> Earlier
                                </Button>
                                <span class="text-sm text-muted">{notice.version} of {latest}</span>
                                <Button variant="subtle" size="sm" disabled={current} onclick={() => selected = notice.version + 1 >= latest ? null : notice.version + 1}>
                                    Newer <Icon name="right" size={15} />
                                </Button>
                            </div>
                            {#if !current}<Button variant="subtle" size="sm" onclick={() => selected = null}>Back to latest</Button>{/if}
                        </Card>
                    {/if}
                    {#key notice.version}<NoticeReceipts {notice} />{/key}
                {:else}
                    <Card title="My receipt">
                        <p class="text-sm text-muted">{notice.blocking ? 'Acknowledgements apply to this version only.' : 'Opening this notice records when you read it. No acknowledgement is required.'}</p>
                    </Card>
                {/if}
            </div>
        </div>
    {:else}
        <p class="text-sm text-dim">Loading notice…</p>
    {/if}
</div>

{#if editing}
    <NoticeComposer homes={editing.homes} previous={editing.previous} onclose={() => { editing = null; load() }} onpublished={published} />
{/if}
