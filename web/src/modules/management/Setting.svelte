<script>
    import Toggle from '$lib/components/Toggle.svelte'

    let { label, checked, onchange } = $props()
</script>

<label class="flex items-center gap-2 text-sm">
    <Toggle {checked} {onchange} />
    {label}
</label>
