<script>
    let { label, description = null, selected = false, onclick, children } = $props()
</script>

<div class="row" class:selected class:clickable={onclick} {onclick} role={onclick ? 'button' : undefined}>
    <div class="text">
        <span class="label">{label}</span>
        {#if description}<span class="description">{description}</span>{/if}
    </div>
    {@render children?.()}
</div>

<style>
    .row {
        position: relative;
        display: flex;
        align-items: center;
        gap: 14px;
        min-height: 44px;
        padding: 8px 12px;
        border-radius: var(--radius-sm);
        background: var(--surface);
        box-shadow: inset 0 0 0 1px transparent;
        transition: background 140ms var(--ease), box-shadow 140ms var(--ease), color 140ms var(--ease);
    }

    .clickable {
        cursor: pointer;
    }

    .clickable:hover:not(.selected) {
        background: var(--surface-hover);
    }

    .selected {
        background: var(--select-bar);
        color: var(--text);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.16);
    }

    .text {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
    }

    .label {
        font-size: 13.5px;
        font-weight: 600;
        color: var(--text);
        line-height: 1.25;
    }

    .description {
        font-size: 12px;
        color: var(--text-muted);
        line-height: 1.3;
    }

    .selected .description {
        color: var(--dark-2);
    }
</style>
