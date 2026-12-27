<script>
    import { setContext, untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, emitPush, onPush } from '$lib/api.js'
    import { router } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { loadTags } from '$lib/tags.svelte.js'
    import Icon from '$lib/components/Icon.svelte'
    import NoticeContent from './NoticeContent.svelte'
    import { markNotice, noticeError } from './notice.js'

    let { children, onexit } = $props()
    const eligible = $derived(session.open && session.mode === 'mdt' && session.me?.onduty && (session.me.jobOnDuty !== false || session.me.webDesk) &&
        !session.me?.superadmin && session.modules.includes('bulletins') && can('bulletins.view'))
    let mounted = $state(false)
    let checked = $state(-1)
    let issue = $state('')
    let notice = $state.raw(null)
    let remaining = $state(0)
    let busy = $state(false)
    let sequence = 0
    let timer
    let recovering = false
    const locked = $derived(eligible && (checked !== session.generation || !!notice || !!issue))
    setContext('noticeGate', { get locked() { return locked } })

    function current(id, generation) {
        return id === sequence && session.open && eligible && session.generation === generation
    }

    function schedule(seconds = 30) {
        clearTimeout(timer)
        timer = setTimeout(() => refresh(), (Number.isFinite(seconds) ? Math.max(1, Math.min(30, seconds)) : 30) * 1000)
    }

    async function refresh(force = false) {
        if (!eligible) return
        clearTimeout(timer)
        const id = ++sequence
        const generation = session.generation
        if (force) { checked = -1; issue = ''; notice = null }
        busy = false
        let timeout
        try {
            const response = await Promise.race([
                call('bulletins.notices.pending'),
                new Promise((_, reject) => {
                    timeout = setTimeout(() => reject({ code: 'notice_unavailable' }), 10000)
                }),
            ])
            if (!current(id, generation)) return
            if (!Number.isInteger(response?.remaining) || response.remaining < 0 ||
                (response.remaining > 0 && (!response.notice?.id || !response.notice?.version || !response.notice?.body))) {
                throw { code: 'notice_unavailable' }
            }
            remaining = response.remaining
            notice = remaining ? response.notice : null
            issue = ''
            checked = generation
            if (notice) recovering = true
            else {
                mounted = true
                // The initial tag requests may have been refused by the same gate.
                if (recovering) { loadTags(true); emitPush('dashboard.refresh') }
                recovering = false
            }
            schedule(notice?.expiresAt ? notice.expiresAt - response.now : 30)
        } catch (err) {
            if (!current(id, generation)) return
            notice = null
            recovering = true
            issue = noticeError(err)
            schedule(8)
        } finally { clearTimeout(timeout) }
    }

    $effect(() => {
        session.generation
        const enabled = eligible
        checked = -1
        notice = null
        issue = ''
        if (!enabled) return
        untrack(() => refresh(true))
        // Do not unmount a live shell while somebody is writing in an editor.
        const off = onPush('bulletins.noticesChanged', data => {
            // Behind a live gate, refused background polling must not reset the
            // reader's scroll or steal focus. Real publications carry a flag.
            if (data?.blocking === true || (data?.blocking == null && !locked)) refresh(true)
        })
        return () => { off(); sequence++; clearTimeout(timer) }
    })

    async function receipt(row, action) {
        if (busy || row !== notice || checked !== session.generation) return
        const id = sequence
        const generation = session.generation
        busy = true
        try {
            const saved = await markNotice(action, row)
            if (!current(id, generation)) return
            if (action === 'acknowledge') return refresh(true)
            if (!saved?.readAt) throw { code: 'notice_unavailable' }
            notice = { ...row, readAt: saved.readAt }
        } catch (err) {
            if (!current(id, generation)) return
            if (['version_changed', 'notice_closed', 'restricted', 'notice_unread'].includes(err?.code)) return refresh(true)
            issue = noticeError(err)
            notice = null
            schedule(8)
        } finally {
            if (current(id, generation)) busy = false
        }
    }

    // Queue a receipt only after the text has been rendered in the foreground.
    $effect(() => {
        const row = notice
        if (!row || row.readAt || checked !== session.generation) return
        const read = () => { if (!document.hidden) receipt(row, 'read') }
        const afterPaint = requestAnimationFrame(read)
        document.addEventListener('visibilitychange', read)
        return () => {
            cancelAnimationFrame(afterPaint)
            document.removeEventListener('visibilitychange', read)
        }
    })

    // Native modality also covers already-open tool windows. Shell shortcuts listen
    // on window, so intercept them before other handlers can navigate behind us.
    function protect(node) {
        const previous = document.activeElement
        if (node.showModal) node.showModal()
        else node.setAttribute('open', '')
        const key = event => {
            event.stopImmediatePropagation()
            if (event.key === 'Escape') { event.preventDefault(); onexit() }
            else if ((event.ctrlKey || event.metaKey) && ['k', 'w', 'tab'].includes(event.key.toLowerCase())) event.preventDefault()
            else if (event.key === 'BrowserBack' || event.key === 'BrowserForward' ||
                (event.altKey && ['ArrowLeft', 'ArrowRight'].includes(event.key))) event.preventDefault()
        }
        const side = event => {
            if (event.button === 3 || event.button === 4) { event.preventDefault(); event.stopImmediatePropagation() }
        }
        window.addEventListener('keydown', key, true)
        for (const type of ['mousedown', 'mouseup', 'auxclick']) window.addEventListener(type, side, true)
        return { destroy() {
            window.removeEventListener('keydown', key, true)
            for (const type of ['mousedown', 'mouseup', 'auxclick']) window.removeEventListener(type, side, true)
            node.close?.()
            if (previous?.isConnected) previous.focus({ preventScroll: true })
        } }
    }

    function focusText(node) {
        const frame = requestAnimationFrame(() => node.focus({ preventScroll: true }))
        return { destroy: () => cancelAnimationFrame(frame) }
    }
</script>

{#if !eligible || mounted}
    <div class="h-full" inert={locked}>{@render children()}</div>
{/if}
{#if locked}
    <dialog use:protect class:docked={router.dock} aria-labelledby="notice-gate-title" aria-modal="true"
        oncancel={event => { event.preventDefault(); onexit() }}>
        <section class="card">
            <header class="flex shrink-0 items-center gap-3 border-b border-line px-5 py-4">
                <Icon name="bell" size={21} class="shrink-0 text-muted" />
                <h1 id="notice-gate-title" class="flex-1 text-lg font-bold">{notice ? 'Acknowledgement required' : 'Department notices'}</h1>
                {#if notice && remaining > 1}<span class="text-sm text-muted">{remaining} remaining</span>{/if}
            </header>
            {#key notice?.id + ':' + notice?.version}
                <!-- svelte-ignore a11y_no_noninteractive_tabindex (CEF keyboard users need a focusable scroll area for long notices) -->
                <div use:focusText class="min-h-0 overflow-y-auto p-5" role="region" aria-label="Notice text" aria-live="polite" tabindex="0">
                    {#if issue}
                        <p role="alert" class="text-sm text-danger">{issue}</p>
                        <p class="mt-2 text-sm text-muted">We’ll check again shortly. You can close the MDT at any time.</p>
                    {:else if notice}
                        <NoticeContent {notice} />
                        <p class="mt-5 text-sm text-muted">Acknowledge this version to continue. Closing the MDT leaves it pending.</p>
                    {:else}
                        <p class="text-sm text-muted">Checking for required notices…</p>
                    {/if}
                </div>
            {/key}
            <footer class="flex shrink-0 flex-wrap items-center justify-between gap-2 border-t border-line px-5 py-3">
                <Button variant="subtle" onclick={onexit}>Close MDT</Button>
                {#if issue}
                    <Button onclick={() => refresh(true)}>Try again</Button>
                {:else if notice}
                    <Button disabled={!notice.readAt || busy} onclick={() => receipt(notice, 'acknowledge')}>
                        <Icon name="check" size={16} /> {busy && notice.readAt ? 'Saving…' : 'Acknowledge'}
                    </Button>
                {/if}
            </footer>
        </section>
    </dialog>
{/if}

<style>
    dialog {
        width: min(640px, calc(100% - 32px));
        max-height: calc(100% - 32px);
        margin: auto;
        padding: 0;
        border: 0;
        border-radius: var(--radius);
        background: transparent;
        color: var(--text);
        box-shadow: var(--frame);
    }

    dialog::backdrop { background: #040912d9; }
    dialog.docked {
        width: min(calc(100% - 24px), max(36vw, 520px));
        margin-right: 0.8vw;
    }
    dialog.docked::backdrop {
        left: auto;
        width: min(100%, max(37vw, 536px));
    }
    section { max-height: calc(100dvh - 40px); }
</style>
