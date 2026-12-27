<script>
    let { checked = false, onchange } = $props()
</script>

<button class="toggle" class:on={checked} onclick={() => onchange?.(!checked)} role="switch" aria-checked={checked} aria-label="Toggle">
    <span></span>
</button>

<style>
    .toggle {
        width: 40px;
        height: 22px;
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.12);
        box-shadow: inset 0 0 0 1px var(--border-strong);
        position: relative;
        flex: none;
        transition: background 160ms var(--ease), box-shadow 160ms var(--ease);
    }

    .toggle:focus-visible {
        outline: 2px solid var(--accent);
        outline-offset: 2px;
    }

    .toggle span {
        position: absolute;
        top: 3px;
        left: 3px;
        width: 16px;
        height: 16px;
        border-radius: 999px;
        background: var(--dark-2);
        box-shadow: 0 2px 4px rgba(0, 0, 0, 0.35);
        transition: transform 160ms var(--spring), background 160ms var(--ease);
    }

    .toggle.on {
        background: var(--accent);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.18);
    }

    .toggle.on span {
        background: #ffffff;
        transform: translateX(18px);
    }
</style>
