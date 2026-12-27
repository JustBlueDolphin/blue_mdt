<script>
    let { type, variant = 'filled', size = 'md', disabled = false, onclick, class: className = '', children } = $props()
</script>

<button {type} class="btn {variant} {size} {className}" {disabled} {onclick}>
    {@render children?.()}
</button>

<style>
    .btn {
        height: 36px;
        padding: 0 15px;
        font-family: var(--font);
        font-size: 13px;
        font-weight: 600;
        letter-spacing: 0.005em;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 7px;
        border-radius: var(--radius-sm);
        transition: background 140ms var(--ease), border-color 140ms var(--ease), color 140ms var(--ease), transform 100ms var(--ease);
    }

    .btn:active:not(:disabled) {
        transform: scale(0.985);
    }

    .btn:focus-visible {
        outline: 2px solid var(--accent);
        outline-offset: 2px;
    }

    .btn:disabled {
        opacity: 0.4;
        cursor: not-allowed;
    }

    .sm {
        height: 30px;
        padding: 0 12px;
        font-size: 12px;
    }

    .lg {
        height: 42px;
        padding: 0 20px;
        font-size: 14px;
    }

    .filled {
        background: #f8fafc;
        color: #0f131c;
    }

    .filled:hover:not(:disabled) {
        background: #ffffff;
    }

    .accent {
        background: var(--accent);
        color: #ffffff;
        box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.22);
    }

    .accent:hover:not(:disabled) {
        background: var(--accent-hover);
    }

    .outline {
        background: var(--surface);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }

    .outline:hover:not(:disabled) {
        background: var(--surface-hover);
    }

    .subtle {
        color: var(--text-muted);
    }

    .subtle:hover:not(:disabled) {
        background: var(--surface);
        color: var(--text);
    }

    .danger {
        background: rgba(248, 113, 113, 0.16);
        color: #fca5a5;
        box-shadow: inset 0 0 0 1px rgba(248, 113, 113, 0.32);
    }

    .danger:hover:not(:disabled) {
        background: var(--red-dark);
        color: #ffffff;
        box-shadow: none;
    }
</style>
