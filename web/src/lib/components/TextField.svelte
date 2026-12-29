<script>
    import Field from './Field.svelte'

    let {
        value = $bindable(''),
        label = null,
        hint = null,
        error = null,
        placeholder = '',
        type = 'text',
        maxlength = undefined,
        disabled = false,
        class: className = '',
        onenter,
        oninput,
    } = $props()
</script>

<Field {label} {hint} {error} class={className}>
    <input
        class="h-9 min-w-0 px-3 text-sm"
        {type}
        {placeholder}
        aria-label={label || placeholder}
        aria-invalid={error ? true : undefined}
        {maxlength}
        {disabled}
        bind:value
        {oninput}
        onkeydown={(e) => e.key === 'Enter' && onenter?.(value)}
    />
</Field>
