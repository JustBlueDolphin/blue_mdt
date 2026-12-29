<script>
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { session } from '../session.svelte.js'
    import { confirm, toast } from '../ui.svelte.js'
    import Modal from './Modal.svelte'

    let { onclose } = $props()
    let busy = $state(false)
    let error = $state('')
    let code = $state('')
    let expires = $state(0)
    let seconds = $state(0)
    const local = $derived(session.browser?.origin?.startsWith('http://127.0.0.1:'))

    $effect(() => {
        const end = expires
        if (!end) return
        const timer = setInterval(() => {
            seconds = Math.max(0, Math.ceil((end - Date.now()) / 1000))
            if (!seconds) { code = ''; clearInterval(timer) }
        }, 500)
        return () => clearInterval(timer)
    })

    async function issue() {
        if (busy) return
        error = code = ''
        busy = true
        try {
            const result = await call('web.pair')
            code = result.code.match(/.{4}/g).join('-')
            seconds = result.expiresIn
            expires = Date.now() + seconds * 1000
        } catch (err) { error = errorText(err) }
        finally { busy = false }
    }

    async function revoke() {
        if (busy || !await confirm({ title: 'Sign out all browsers?', confirm: 'Sign out all', danger: true,
            body: 'This also cancels unused pairing codes for your character. Your in-game MDT will stay open.' })) return
        busy = true
        error = ''
        try {
            await call('web.revoke')
            code = ''
            expires = seconds = 0
            toast('All browsers signed out', 'success')
        } catch (err) { error = errorText(err) }
        finally { busy = false }
    }
</script>

<Modal title="Browser access" {onclose} draftKey={false}>
    <div class="flex flex-col gap-4 text-sm">
        <div class="flex flex-col gap-1">
            <p>Open this address in your browser and enter a one-time code for <strong>{session.me.name}</strong>.</p>
            <strong class="select-text break-all text-base">{session.browser.origin}</strong>
            {#if session.browser.tailscale}
                <p class="text-muted">Connect to Tailscale with your approved staff account. Stay in FiveM and on duty while using the website.</p>
            {:else if local}
                <p class="text-muted">This address works only on the computer running the server.</p>
            {/if}
        </div>
        {#if code}
            <div class="flex flex-col gap-1 rounded-md bg-rail px-4 py-3 text-center">
                <strong class="select-text font-mono text-2xl tracking-wider" role="status">{code}</strong>
                <p class="text-muted">Expires in {Math.floor(seconds / 60)}:{String(seconds % 60).padStart(2, '0')}</p>
            </div>
            <p>Keep your code private. A new code replaces the previous one.</p>
        {:else if !session.browser.canPair}
            <p>Go on duty to pair a browser. You can still sign out other devices.</p>
        {:else}
            <p class="text-muted">{expires ? 'Your code has expired. ' : ''}Each code works once and expires after two minutes.</p>
        {/if}
        {#if error}<p role="alert" class="text-danger">{error}</p>{/if}
    </div>
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={revoke}>Sign out all browsers</Button>
        <Button disabled={busy || !session.browser.canPair} onclick={issue}>{expires ? 'Get new code' : 'Get pairing code'}</Button>
    {/snippet}
</Modal>
