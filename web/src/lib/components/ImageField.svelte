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
    import { website, uploadImage } from '../browser.js'
    import { ui } from '../ui.svelte.js'
    import { session } from '../session.svelte.js'
    import Icon from './Icon.svelte'

    let { value = $bindable(null), purpose, label = 'Photo', disabled = false, onchange = null, size = 140 } = $props()

    let pasting = $state(false)
    let link = $state('')
    let busy = $state('')
    let error = $state(null)
    let picker = $state()
    let file = $state.raw(null)
    let preview = $state('')
    // An upload and a record write are separate operations. Retry only the latter.
    let pending = $state.raw(null)
    let hovering = $state(false)
    let upload
    let dragDepth = 0
    const files = $derived(website && session.upload?.files && !disabled)
    const maxBytes = $derived(Math.min(session.upload?.maxBytes ?? 4 * 1024 * 1024, 4 * 1024 * 1024))
    const limit = $derived(Number((maxBytes / 1048576).toFixed(2)) + ' MB')

    function cancelFile() {
        if (preview) URL.revokeObjectURL(preview)
        preview = ''
        file = null
        pending = null
        pasting = false
        link = ''
        error = null
    }

    function selectFile(list) {
        if (!files || busy || pending || !list?.length) return
        cancelFile()
        const item = list[0]
        if (list.length !== 1) { error = 'Choose one image at a time.'; return }
        if (!item.size || !['image/jpeg', 'image/png', 'image/webp'].includes(item.type)) {
            error = 'Choose a JPEG, PNG or WebP image.'
            return
        }
        if (item.size > maxBytes) { error = 'Choose an image up to ' + limit + '.'; return }
        file = item
        preview = URL.createObjectURL(item)
    }

    function drag(event) {
        if (!event.dataTransfer?.types.includes('Files')) return
        event.preventDefault()
        if (!files || busy || pending) { event.dataTransfer.dropEffect = 'none'; return }
        event.dataTransfer.dropEffect = 'copy'
        if (event.type === 'dragenter') dragDepth++
        if (event.type === 'dragleave') dragDepth = Math.max(0, dragDepth - 1)
        hovering = event.type === 'dragover' || dragDepth > 0
        if (event.type === 'drop') {
            dragDepth = 0
            hovering = false
            selectFile(event.dataTransfer.files)
        }
    }

    function paste(event) {
        if (!files || busy || pending || !event.clipboardData?.files.length) return
        event.preventDefault()
        event.stopPropagation()
        selectFile(event.clipboardData.files)
    }

    async function sendFile() {
        upload = new AbortController()
        const response = await uploadImage(purpose, file, upload.signal)
        if (response.error === 'upload_failed') throw new Error('Upload failed. Try again or cancel to paste an image link.')
        if (!response.ok) throw new Error(response.error === 'too_large' ? 'Choose an image up to ' + limit + '.' : errorText(response.error))
        if (!response.data?.url) throw new Error(errorText('upload_failed'))
        return response.data
    }

    let requestId = null
    let disposed = false

    function reveal() {
        if (!requestId) return
        requestId = null
        ui.capturing = false
    }

    $effect(() => onPush('upload.captured', data => {
        if (requestId && data?.requestId === requestId) reveal()
    }))
    $effect(() => {
        if (pending && (pending.generation !== session.generation || pending.purpose !== purpose)) cancelFile()
    })
    onDestroy(() => {
        disposed = true
        upload?.abort()
        cancelFile()
        reveal()
    })

    async function choose(action) {
        if (busy || disabled || ui.capturing || !!pending !== (action === 'retry') || (action === 'file' && (!file || !files))) return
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
                cancelFile()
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
                    : action === 'file' ? await sendFile()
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
                    cancelFile()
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
            else cancelFile()
        } catch (err) {
            if (!disposed && generation === session.generation) error = errorText(err)
        } finally {
            upload = null
            reveal()
            busy = ''
        }
    }
</script>

<div class="flex min-w-0 flex-col gap-1.5" role="group" aria-label={label} aria-busy={!!busy} class:dropzone={files} class:hovering
    ondragenter={drag} ondragover={drag} ondragleave={drag} ondrop={drag} onpaste={paste}>
    <span class="label">{label}</span>
    <div class="flex flex-wrap items-end gap-3">
        <div class="grid flex-none place-items-center overflow-hidden rounded-box-sm bg-well text-dim" style="width: {size}px; height: {size}px">
            {#if preview && (files || pending)}
                <img src={preview} alt="Selected file preview" class="size-full object-contain" onerror={event => {
                    if (event.currentTarget.src === preview) { cancelFile(); error = 'This image could not be opened. Choose another file.' }
                }} />
            {:else if pending}<img src={pending.url} alt="Unsaved selection" class="size-full object-contain" />
            {:else if value}<img src={value} alt="Current selection" class="size-full object-cover" />{:else}<Icon name="image" size={32} />{/if}
        </div>
        {#if !disabled}
            <div class="flex flex-col gap-1.5">
                {#if files}
                    <input bind:this={picker} type="file" accept="image/jpeg,image/png,image/webp" hidden data-no-draft
                        aria-label="Image file" disabled={!!busy} onchange={e => { selectFile(e.currentTarget.files); e.currentTarget.value = '' }} />
                {/if}
                {#if pending}
                    <Button type="button" size="sm" disabled={!!busy} onclick={() => choose('retry')}>{busy ? 'Saving…' : 'Retry save'}</Button>
                    <Button type="button" size="sm" variant="subtle" disabled={!!busy} onclick={cancelFile}>Cancel</Button>
                {:else if files && file}
                    <Button type="button" size="sm" disabled={!!busy} onclick={() => choose('file')}>{busy ? 'Uploading…' : 'Upload image'}</Button>
                    <Button type="button" size="sm" variant="subtle" disabled={!!busy} onclick={cancelFile}>Cancel</Button>
                {:else}
                    {#if files}
                        <Button type="button" size="sm" disabled={!!busy} onclick={() => picker.click()}><Icon name="image" size={14} /> Choose image</Button>
                    {/if}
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
    {:else if files && !pending}
        <span class="wrap-anywhere text-xs text-muted" role="status">
            {#if hovering}Drop your image here
            {:else if file}{file.name} · {Math.ceil(file.size / 1024)} KB · {value ? 'Replaces this photo on upload' : 'Ready to upload'}
            {:else}Drop or paste an image here · JPEG, PNG or WebP up to {limit}{/if}
        </span>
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

<style>
    .dropzone {
        padding: 10px;
        border: 1px dashed var(--line);
        border-radius: var(--radius-sm);
        transition: background 120ms ease, border-color 120ms ease;
    }
    .dropzone:focus-within, .dropzone.hovering { border-color: var(--accent); }
    .dropzone.hovering { background: var(--card-hover); }
</style>
