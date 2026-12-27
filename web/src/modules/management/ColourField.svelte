<script>
    import Field from '$lib/components/Field.svelte'

    let { value = $bindable(), disabled = false } = $props()
</script>

<Field label="Colour">
    <input type="color" class="h-9 w-12 cursor-pointer rounded-md bg-well px-1 disabled:cursor-default"
        value={value || '#868e96'} oninput={(e) => (value = e.currentTarget.value)} {disabled} />
</Field>
