<script>
    import { onMount } from 'svelte'
    import { applyTheme, fetchNui, onMessage } from '$kit'
    import { setConfig } from '$lib/config.js'
    import { canExit, flushLayout, restore, router } from '$lib/router.svelte.js'
    import { session, setSession } from '$lib/session.svelte.js'
    import { loadTags } from '$lib/tags.svelte.js'
    import { settleConfirm, ui } from '$lib/ui.svelte.js'
    import { shiftStart } from '$lib/workspace.js'
    import Shell from '$lib/components/Shell.svelte'
    import NoticeGate from './modules/bulletins/NoticeGate.svelte'
    import Toasts from '$lib/components/Toasts.svelte'
    import { call, onPush } from '$lib/api.js'
    import { closeEditors, discardEditors, refreshOrClose } from '$lib/editorLifecycle.js'
    import { toast } from '$lib/ui.svelte.js'

    let newShift = false
    onMessage('shiftEnded', () => { newShift = true })

    // Closing unmounts every page, so open editors leave their rooms.
    onMessage('open', (message) => {
        setSession(message.mode, message.session ?? {})
        if (session.mode === 'mdt' && session.me?.onduty) {
            session.since = shiftStart(session.me.citizenid, message.session.time ?? Math.floor(Date.now() / 1000), newShift)
            newShift = false
        }
        restore(message.page)
        loadTags(true)
        session.open = true
    })
    onMessage('close', () => {
        session.open = false
        session.identity++
        session.generation++
        ui.palette = false
        ui.toasts = []
        settleConfirm(false)
    })
    onPush('policy.changed', async data => {
        if (data?.generation !== undefined) session.policyGeneration = data.generation
        session.generation++
        if (data?.refresh && session.open && session.mode === 'mdt') {
            const identity = ++session.identity
            await refreshOrClose(async () => {
                const next = await call('mdt.session')
                if (identity === session.identity) setSession('mdt', next)
            }, () => {
                if (identity === session.identity) return exit(true)
            })
        }
        if (session.open && session.mode === 'mdt') loadTags(true)
    })

    let closing = null
    async function exit(force = false) {
        if (!session.open || (closing && force !== true)) return
        const attempt = closing = {}
        const identity = session.identity
        const current = () => closing === attempt && session.open && identity === session.identity
        if (force === true) settleConfirm(false)
        try {
            if (force !== true && (ui.confirm || !await canExit())) return
            if (!current()) return
            await finishExit(current)
        } finally {
            if (closing === attempt) closing = null
        }
    }

    async function finishExit(current) {
        try {
            await fetchNui('requestClose')
            if (!current()) return
            await Promise.all([closeEditors(toast), Promise.race([flushLayout(), new Promise(resolve => setTimeout(resolve, 400))])])
            if (current()) await fetchNui('close')
        } catch {
            if (!current()) return
            fetchNui('close').catch(() => {})
            discardEditors(); toast('MDT closed; unsent edits were kept as drafts.', 'error') }
    }
    onMessage('requestClose', request => {
        if (request?.ticket) fetchNui('closeReview', { ticket: request.ticket }).catch(() => {})
        exit()
    })

    onMount(async () => {
        const config = await fetchNui('getConfig')
        if (config) {
            applyTheme(config.primaryColor, config.primaryShade)
            setConfig(config)
        }
    })
</script>

<main data-reading={router.reading} class="h-full" class:invisible={ui.capturing}>
    {#if session.open}
        <NoticeGate onexit={() => exit(true)}>
            <Shell onexit={exit} />
        </NoticeGate>
    {/if}
    <Toasts />
</main>
