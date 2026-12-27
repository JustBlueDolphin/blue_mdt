<script>
    import { Button } from '$kit'
    import { changed } from '../autosave.js'
    let { details } = $props()
    const state = $derived(details.state)
</script>

{#if state.saving}
    <span class="text-[13px] text-muted" role="status">Saving…</span>
{:else if state.failed}
    <Button variant="subtle" size="sm" onclick={details.save}>Retry save</Button>
{:else if state.saved && changed(state.form, state.saved)}
    <Button size="sm" variant="subtle" onclick={details.save}>Save</Button>
{:else}
    <span class="text-[13px] text-dim">Saved</span>
{/if}
