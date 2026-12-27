<script>
    // One strip to filter a list or to switch between the parts of a page: options [{ value, label }], the chosen one
    // lit. `all` names the choice for no filter (value null); all={null} leaves it out.
    let { options, value = null, all = 'All', onchange } = $props()
</script>

<div class="chips">
    {#if all}<button class="chip" class:on={value === null} onclick={() => onchange(null)}>{all}</button>{/if}
    {#each options as option (option.value)}
        <button class="chip" class:on={value === option.value} onclick={() => onchange(value === option.value && all ? null : option.value)}>{option.label}</button>
    {/each}
</div>
