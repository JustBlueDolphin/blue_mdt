<script>
    import { onMount } from 'svelte'
    import { applyTheme, dispatch, fetchNui, onMessage } from '$kit'
    import { setConfig } from '$lib/config.js'
    import { flushLayout, restore, router } from '$lib/router.svelte.js'
    import { session, setSession } from '$lib/session.svelte.js'
    import { loadTags } from '$lib/tags.svelte.js'
    import { settleConfirm, ui } from '$lib/ui.svelte.js'
    import { shiftStart } from '$lib/workspace.js'
    import Shell from '$lib/components/Shell.svelte'
    import NoticeGate from './modules/bulletins/NoticeGate.svelte'
    import Toasts from '$lib/components/Toasts.svelte'
    import { call, errorText, onPush } from '$lib/api.js'
    import { website, browserInfo, pairBrowser, selectBrowser, listenBrowser, logoutBrowser } from '$lib/browser.js'
    import { clearBrowserStorage, openBrowserStorage } from '$lib/storage.js'
    import WebLogin from '$lib/components/WebLogin.svelte'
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

    let info = $state(null)
    let signing = $state(false)
    let problem = $state('')

    function clearBrowser(reason) {
        clearBrowserStorage()
        discardEditors()
        dispatch('close')
        router.tabs = []
        router.recent = []
        setSession(null, {})
        info = info ? { name: info.name } : null
        problem = reason ? errorText(reason) : ''
    }

    async function signOut() {
        const response = await logoutBrowser()
        clearBrowser(response.ok ? null : response.error)
        // Drop mounted documents, in-memory drafts and module state on a shared computer.
        if (response.ok) location.replace('/')
    }

    async function connect({ code, citizenid } = {}) {
        if (signing) return
        signing = true
        problem = ''
        try {
            if (!citizenid) {
                const result = await (code ? pairBrowser(code) : browserInfo())
                if (!result.ok) {
                    if (result.error === 'web_session') clearBrowser(result.error)
                    else problem = errorText(result.error)
                    return
                }
                info = result.data
                if (!info.characters) clearBrowserStorage()
                citizenid = info.selected ?? (info.characters?.length === 1 && info.characters[0].citizenid)
            }
            if (!citizenid) return
            const response = await selectBrowser(citizenid, clearBrowser)
            if (!response.ok) return clearBrowser(response.error)
            const config = response.data.config
            if (config) {
                applyTheme(config.primaryColor, config.primaryShade)
                setConfig(config)
            }
            openBrowserStorage(citizenid)
            dispatch('open', { mode: 'mdt', session: response.data })
            listenBrowser(dispatch)
        } catch {
            clearBrowser('no_response')
        } finally { signing = false }
    }

    let closing = false
    async function exit() {
        if (closing || (website && !session.open)) return
        closing = true
        try {
            if (website) {
                try { await Promise.all([closeEditors(toast), flushLayout()]) }
                finally { if (session.open) await signOut() }
                return
            }
            await fetchNui('requestClose')
            await Promise.all([closeEditors(toast), Promise.race([flushLayout(), new Promise(resolve => setTimeout(resolve, 400))])])
            await fetchNui('close')
        } catch {
            if (website) return
            fetchNui('close').catch(() => {})
            discardEditors(); toast('MDT closed; unsent edits were kept as drafts.', 'error') }
        finally { closing = false }
    }
    onMessage('requestClose', exit)

    onMount(async () => {
        if (website) {
            applyTheme('blue', 8)
            await connect()
            return
        }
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
    {:else if website}
        <WebLogin {info} busy={signing} error={problem} onpair={code => connect({ code })} onselect={citizenid => connect({ citizenid })}
            onretry={() => connect()} onsignout={signOut} />
    {/if}
    <Toasts />
</main>
