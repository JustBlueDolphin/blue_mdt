<script>
    import { watchForm } from '../drafts.js'
    import { session } from '../session.svelte.js'

    let { scope } = $props()
    let host = $state()
    let available = $state(false)
    let warning = $state(false)
    let form
    $effect(() => {
        const cid = session.me?.citizenid
        if (!cid || !host || !scope || session.mode !== 'mdt') return
        const root = host.closest('[role="dialog"], [data-mdt-page]')
        const key = 'blue_mdt.form.' + JSON.stringify([cid, scope])
        form = watchForm(root, key, (ready, failed) => { available = ready; warning = failed })
        return () => form.destroy()
    })
</script>

<div bind:this={host} class:hidden={!available && !warning} class="notice mx-4 mt-3 flex shrink-0 items-center gap-4" style="--tone: var(--tone-amber)" role="status">
    {#if warning}<span class="text-danger">Device storage unavailable. Keep this session open until saved.</span>{/if}
    {#if available}
        <span class="flex-1">You left this form with text that was not sent.</span>
        <button class="label hover:text-text" onclick={() => form.restore()}>Restore</button>
        <button class="label hover:text-text" onclick={() => form.discard()}>Discard</button>
    {/if}
</div>
