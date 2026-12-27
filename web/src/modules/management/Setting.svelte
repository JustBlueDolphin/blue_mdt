<script>
    // The kit switch has a generic accessible name. Give it the same name as its visible label.
    import { Toggle } from '$kit'

    let { label, checked, onchange } = $props()

    function nameSwitch(node) {
        const control = node.querySelector('[role="switch"]')
        $effect(() => control?.setAttribute('aria-label', label))
    }
</script>

<label class="flex items-center gap-2 text-sm" use:nameSwitch>
    <Toggle {checked} {onchange} />
    {label}
</label>
