<script>
    // The enclosing <label> names the switch. Use a fixed name for labels
    // which only display a changing value, such as the city budget's On/Off.
    let { checked = false, onchange, label } = $props()
</script>

<button type="button" role="switch" aria-checked={!!checked} aria-label={label}
    onclick={() => onchange?.(!checked)}></button>

<style>
    button {
        display: flex;
        flex: none;
        align-items: center;
        width: 40px;
        height: 22px;
        padding: 3px;
        border-radius: 999px;
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }
    button::before {
        content: '';
        width: 16px;
        height: 16px;
        border-radius: 50%;
        background: var(--text-muted);
    }
    button[aria-checked=true] { background: var(--accent); box-shadow: none; }
    button[aria-checked=true]::before { transform: translateX(18px); background: var(--action-ink); }
    @media (prefers-reduced-motion: no-preference) {
        button, button::before { transition: background-color 140ms, transform 140ms; }
    }
</style>
