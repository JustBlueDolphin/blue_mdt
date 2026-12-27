<script>
    import { setContext, untrack } from 'svelte'

    let { load, ...props } = $props()
    // Parts deep in a page can ask which tab they are in (RecordTools does).
    if (untrack(() => props.tab)) setContext('tab', () => props.tab)
    let pending = $derived(load())
</script>
{#await pending}
    <p class="p-4 text-sm text-dim">Loading…</p>
{:then loaded}
    <loaded.default {...props} />
{:catch}
    <p class="p-4 text-sm text-danger">Could not load this page.</p>
{/await}
