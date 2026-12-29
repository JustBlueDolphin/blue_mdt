<script>
    import Field from './Field.svelte'

    let { value = $bindable(''), label = null, hint = null, error = null, placeholder = '', rows = 4, maxlength = undefined, disabled = false, class: className = '' } = $props()
</script>

<Field {label} {hint} {error} class={className}>
    <textarea class="resize-y px-3 py-2 text-sm leading-6" {placeholder} aria-label={label || placeholder} aria-invalid={error ? true : undefined} {rows} {maxlength} {disabled} bind:value></textarea>
</Field>
