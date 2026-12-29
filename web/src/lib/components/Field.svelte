<script>
    // A labelled form row. Put any input inside.
    let { label = null, hint = null, error = null, class: className = '', children } = $props()
</script>

<label class="flex min-w-0 flex-col gap-1.5 {className}">
    {#if label}<span class="label">{label}</span>{/if}
    {@render children?.()}
    {#if error}
        <span role="alert" class="text-[13px] text-danger">{error}</span>
    {:else if hint}
        <span class="text-[13px] text-dim">{hint}</span>
    {/if}
</label>
