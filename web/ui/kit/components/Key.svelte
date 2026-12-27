<script>
    let { children } = $props()
</script>

<kbd>{@render children?.()}</kbd>

<style>
    kbd {
        min-width: 22px;
        height: 22px;
        padding: 0 6px;
        flex: none;
        display: inline-grid;
        place-items: center;
        background: rgba(255, 255, 255, 0.11);
        color: var(--text);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.16);
        border-radius: 6px;
        font-family: var(--font-mono);
        font-size: 11px;
        font-weight: 600;
        line-height: 1;
        text-transform: uppercase;
    }
</style>
