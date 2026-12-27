<script>
    import Field from './Field.svelte'

    // options: [{ value, label }]
    let { value = $bindable(), options = [], label = null, hint = null, disabled = false, placeholder = null, class: className = '', onchange } = $props()
</script>

<Field {label} {hint} class={className}>
    <select class="h-9 min-w-0 px-2.5 text-sm" aria-label={label ?? placeholder} bind:value {disabled} onchange={() => onchange?.(value)}>
        {#if placeholder}<option value={null}>{placeholder}</option>{/if}
        {#each options as option (option.value)}
            <option value={option.value}>{option.label}</option>
        {/each}
    </select>
</Field>
