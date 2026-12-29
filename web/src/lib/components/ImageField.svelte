<script module>
    let nextRequest = 0
</script>

<script>
    // The server handles Arkser uploads. This field receives a checked URL for both actions.
    //   <ImageField purpose="officer.photo" bind:value onchange={save} />
    // `purpose` must be registered on the server with mdt.upload.purpose(name, { permission }).
    import { onDestroy } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText, onPush } from '../api.js'
    import { ui } from '../ui.svelte.js'
    import { session } from '../session.svelte.js'
    import Icon from './Icon.svelte'

    let { value = $bindable(null), purpose, label = 'Photo', disabled = false, onchange = null, size = 140 } = $props()

    let pasting = $state(false)
    let link = $state('')
    let busy = $state('')
    let error = $state(null)
    // An upload and a record write are separate operations. Retry only the latter.
    let pending = $state.raw(null)
    let requestId = null
    let disposed = false

    function resetSelection() {
        pending = null
        pasting = false
        link = ''
        error = null
    }

    function reveal() {
        if (!requestId) return
        requestId = null
        ui.capturing = false
    }

    $effect(() => onPush('upload.captured', data => {
        if (requestId && data?.requestId === requestId) reveal()
    }))
    $effect(() => {
        if (pending && (pending.generation !== session.generation || pending.purpose !== purpose)) resetSelection()
    })
    onDestroy(() => {
        disposed = true
        reveal()
    })

    async function choose(action) {
        if (busy || disabled || ui.capturing || !!pending !== (action === 'retry')) return
        const generation = session.generation
        const original = value
        const target = purpose
        busy = action
        error = null
        try {
            if (action === 'remove') {
                if (!onchange) value = null
                else if (await onchange('') === false) {
                    error = 'Could not remove the photo. Try again.'
                    return
                }
                resetSelection()
                return
            }
            if (action === 'capture') {
                // Give FiveM time to paint a clean frame. Restore the tablet as soon as that frame is ready.
                requestId = ++nextRequest
                ui.capturing = true
                await new Promise(resolve => setTimeout(resolve, 150))
                if (disposed || generation !== session.generation || target !== purpose || disabled) return
            }
            if (!pending) {
                const result = action === 'capture'
                    ? await call('upload.capture', { purpose, requestId })
                    : await call('upload.check', { url: link.trim() })
                reveal()
                if (disposed) return
                if (generation !== session.generation || target !== purpose || disabled || value !== original) {
                    error = errorText('stale')
                    return
                }
                if (!result?.url) throw new Error(errorText('upload_failed'))
                if (!onchange) {
                    value = result.url
                    resetSelection()
                    return
                }
                pending = { url: result.url, generation, purpose: target, original }
                pasting = false
                link = ''
            }
            if (pending.generation !== session.generation || pending.purpose !== purpose || pending.original !== value) {
                error = errorText('stale')
                return
            }
            busy = 'save'
            const saved = await onchange(pending.url, action === 'retry')
            if (disposed || generation !== session.generation) return
            if (saved === false) error = 'Could not save the image to this record. Try again or cancel.'
            else resetSelection()
        } catch (err) {
            if (!disposed && generation === session.generation) error = errorText(err)
        } finally {
            reveal()
            busy = ''
        }
    }
</script>

<div class="flex min-w-0 flex-col gap-1.5" role="group" aria-label={label} aria-busy={!!busy}>
    <span class="label">{label}</span>
    <div class="flex flex-wrap items-end gap-3">
        <div class="grid flex-none place-items-center overflow-hidden rounded-box-sm bg-well text-dim" style="width: {size}px; height: {size}px">
            {#if pending}<img src={pending.url} alt="Unsaved selection" class="size-full object-contain" />
            {:else if value}<img src={value} alt="Current selection" class="size-full object-cover" />{:else}<Icon name="image" size={32} />{/if}
        </div>
        {#if !disabled}
            <div class="flex flex-col gap-1.5">
                {#if pending}
                    <Button type="button" size="sm" disabled={!!busy} onclick={() => choose('retry')}>{busy ? 'Saving…' : 'Retry save'}</Button>
                    <Button type="button" size="sm" variant="subtle" disabled={!!busy} onclick={resetSelection}>Cancel</Button>
                {:else}
                    {#if session.upload?.capture}
                        <Button type="button" size="sm" variant="filled" disabled={!!busy} onclick={() => choose('capture')}><Icon name="camera" size={14} /> {busy === 'capture' ? 'Uploading…' : 'Take photo'}</Button>
                    {/if}
                    <Button type="button" size="sm" variant="subtle" disabled={!!busy} onclick={() => (pasting = !pasting)}><Icon name="link" size={14} /> Paste link</Button>
                    {#if value}
                        <Button
                            type="button"
                            disabled={!!busy}
                            size="sm"
                            variant="subtle"
                            onclick={() => choose('remove')}><Icon name="trash" size={14} /> Remove</Button
                        >
                    {/if}
                {/if}
            </div>
        {/if}
    </div>
    {#if pending && !busy}
        <span class="text-xs text-muted" role="status">The image is ready. Retrying saves it without uploading again.</span>
    {/if}
    {#if pasting && !disabled}
        <div class="flex gap-1.5">
            <input class="h-8 min-w-0 flex-1 px-3 text-sm" aria-label="Image link" placeholder="https://…" disabled={!!busy} bind:value={link}
                onkeydown={e => {
                    if (e.key === 'Enter') {
                        e.preventDefault()
                        if (link.trim()) choose('paste')
                    }
                }} />
            <Button type="button" size="sm" disabled={!!busy || !link.trim()} onclick={() => choose('paste')}>{busy === 'paste' ? 'Checking…' : 'Use'}</Button>
        </div>
    {/if}
    {#if error}<span class="text-xs text-danger" role="alert">{error}</span>{/if}
</div>
