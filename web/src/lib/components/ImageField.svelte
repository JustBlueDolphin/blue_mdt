<script>
    // A photo: take a screenshot (uploaded to FiveManage by the server) or paste an https image link.
    // The capture button only shows when the server has the FiveManage key and a screenshot resource.
    //   <ImageField purpose="officer.photo" bind:value onchange={save} />
    // `purpose` must be registered on the server with mdt.upload.purpose(name, { permission }).
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { ui } from '../ui.svelte.js'
    import { session } from '../session.svelte.js'
    import Field from './Field.svelte'
    import Icon from './Icon.svelte'

    let { value = $bindable(null), purpose, label = 'Photo', disabled = false, onchange = null, size = 140 } = $props()

    let pasting = $state(false)
    let link = $state('')
    let busy = $state(false)
    let error = $state(null)

    async function capture() {
        busy = true
        error = null
        // Hide the MDT for the shot, then bring it back.
        ui.capturing = true
        await new Promise((resolve) => setTimeout(resolve, 150))
        try {
            const result = await call('upload.capture', { purpose })
            value = result.url
            onchange?.(value)
        } catch (err) {
            error = errorText(err)
        } finally {
            ui.capturing = false
            busy = false
        }
    }

    async function paste() {
        error = null
        try {
            const result = await call('upload.check', { url: link.trim() })
            value = result.url
            pasting = false
            link = ''
            onchange?.(value)
        } catch (err) {
            error = errorText(err)
        }
    }
</script>

<Field {label} {error}>
    <div class="flex items-end gap-3">
        <div class="grid flex-none place-items-center overflow-hidden rounded-box-sm bg-well text-dim" style="width: {size}px; height: {size}px">
            {#if value}<img src={value} alt="" class="size-full object-cover" />{:else}<Icon name="image" size={32} />{/if}
        </div>
        {#if !disabled}
            <div class="flex flex-col gap-1.5">
                {#if session.upload?.capture}
                    <Button size="sm" variant="filled" disabled={busy} onclick={capture}><Icon name="camera" size={14} /> {busy ? 'Taking…' : 'Take photo'}</Button>
                {/if}
                <Button size="sm" variant="subtle" onclick={() => (pasting = !pasting)}><Icon name="link" size={14} /> Paste link</Button>
                {#if value}
                    <Button
                        size="sm"
                        variant="subtle"
                        onclick={() => {
                            value = null
                            onchange?.('')
                        }}><Icon name="trash" size={14} /> Remove</Button
                    >
                {/if}
            </div>
        {/if}
    </div>
    {#if pasting}
        <div class="flex gap-1.5">
            <input class="h-8 min-w-0 flex-1 px-3 text-sm" placeholder="https://…" bind:value={link} onkeydown={(e) => e.key === 'Enter' && paste()} />
            <Button size="sm" onclick={paste}>Use</Button>
        </div>
    {/if}
</Field>
