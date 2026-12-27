<script>
    // A department's short name beside its colour: <Dept of={row.department} />
    let { of } = $props()
</script>

{#if of}
    <span class="inline-flex items-center gap-1.5 whitespace-nowrap"><span class="h-3 w-1 rounded-full" style="background: {of.colour ?? 'var(--tone-grey)'}"></span>{of.short}</span>
{/if}
