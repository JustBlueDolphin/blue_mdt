<script>
    import { onMount } from 'svelte'
    import { applyTheme, fetchNui, onMessage } from '$kit'
    import { setConfig } from '$lib/config.js'
    import { flushLayout, restore, router } from '$lib/router.svelte.js'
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
        session.generation++
        ui.palette = false
        ui.toasts = []
        settleConfirm(false)
    })
    onPush('policy.changed', async data => {
        if (data?.generation !== undefined) session.policyGeneration = data.generation
        session.generation++
        if (data?.refresh && session.open && session.mode === 'mdt') {
            await refreshOrClose(async () => setSession('mdt', await call('mdt.session')), exit)
        }
        if (session.open && session.mode === 'mdt') loadTags(true)
    })

    let closing = false
    async function exit() {
        if (closing) return
        closing = true
        try {
            await fetchNui('requestClose')
            await Promise.all([closeEditors(toast), Promise.race([flushLayout(), new Promise(resolve => setTimeout(resolve, 400))])])
            await fetchNui('close')
        } catch {
            fetchNui('close').catch(() => {})
            discardEditors(); toast('MDT closed; unsent edits were kept as drafts.', 'error') }
        finally { closing = false }
    }
    onMessage('requestClose', exit)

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
        <NoticeGate onexit={exit}>
            <Shell onexit={exit} />
        </NoticeGate>
    {/if}
    <Toasts />
</main>
