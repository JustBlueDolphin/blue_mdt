<script>
    import { onMount } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { website } from '../browser.js'
    import { config } from '../config.js'
    import { can, session } from '../session.svelte.js'
    import { toast } from '../ui.svelte.js'
    import Modal from './Modal.svelte'
    import StatusPicker from './StatusPicker.svelte'
    import TextField from './TextField.svelte'

    let { onclose } = $props()
    let callsign = $state('')
    let allowed = $state(false)
    let busy = $state(false)
    let error = $state('')

    onMount(() => {
        const me = session.me
        callsign = me.callsign ?? ''
        if (!can('officers.callsign')) return
        call('officer.profile').then(profile => {
            allowed = me === session.me && profile.self && profile.can.callsign
        }).catch(err => error = errorText(err))
    })

    async function save() {
        if (!allowed || busy || callsign === (session.me.callsign ?? '')) return
        const me = session.me
        busy = true
        try {
            const saved = await call('officer.update', { callsign })
            if (me !== session.me) return
            me.callsign = saved.callsign
            toast('Callsign saved', 'success')
            onclose()
        } catch (err) {
            error = errorText(err)
        } finally {
            busy = false
        }
    }
</script>

<Modal draftKey="my-callsign" title="My status" width={680} {onclose}>
    {#if website}
        <p class="text-muted">Set your duty status from the in-game MDT.</p>
    {:else}
        <StatusPicker />
    {/if}
    {#if allowed}
        <div class="flex items-end gap-3">
            <TextField class="flex-1" label="Callsign" bind:value={callsign} maxlength={config.callsignLength} disabled={busy} onenter={save} />
            <Button disabled={busy || callsign === (session.me.callsign ?? '')} onclick={save}>Save</Button>
        </div>
    {/if}
    {#if error}<p class="text-sm text-danger" role="alert">{error}</p>{/if}
</Modal>
