<script>
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, errorText } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import TextField from '$lib/components/TextField.svelte'
    import { recordError } from './common.js'

    let { value = $bindable(''), disabled = false, onlocate } = $props()
    let busy = $state(false)
    async function locate() {
        const before = value
        busy = true
        try {
            const { location } = await call('records.here')
            if (value !== before || disabled) return
            value = location
            await onlocate?.()
        } catch (err) { toast(recordError(err) ?? errorText(err), 'error') }
        finally { busy = false }
    }
</script>

<div class="flex flex-wrap items-end gap-2">
    <TextField label="Location" class="min-w-32 flex-1" bind:value maxlength={160} {disabled} placeholder="Street, area or postal" />
    {#if !website && !disabled && can('reports.view')}
        <Button variant="subtle" disabled={busy} onclick={locate}>{busy ? 'Locating…' : 'My location'}</Button>
    {/if}
</div>
