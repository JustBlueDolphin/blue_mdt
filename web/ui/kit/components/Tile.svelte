<script>
    let { label, sublabel = null, meta = null, selected = false, active = false, activeLabel = 'Equipped', onclick, children } = $props()
</script>

<button class="tile" class:selected {onclick}>
    <div class="media">
        {@render children?.()}
    </div>
    <div class="caption">
        <span class="label">
            {label}{#if active}<span class="active">&nbsp;·&nbsp;{activeLabel}</span>{/if}
        </span>
        <span class="sub">
            <span class="sublabel">{sublabel ?? ''}</span>
            {#if meta}<span class="meta">{meta}</span>{/if}
        </span>
        {#if active}
            <svg class="check" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round">
                <path d="M5 12l5 5L20 7" />
            </svg>
        {/if}
    </div>
</button>

<style>
    .tile {
        position: relative;
        display: flex;
        flex-direction: column;
        text-align: left;
        border-radius: var(--radius-sm);
        background: var(--surface);
        box-shadow: var(--inset);
        overflow: hidden;
        transition: background 140ms var(--ease), box-shadow 140ms var(--ease);
    }

    .tile:hover {
        background: var(--surface-hover);
    }

    .tile.selected {
        background: var(--accent-25);
        box-shadow: inset 0 0 0 1px var(--accent-light);
    }

    .media {
        flex: 1;
        aspect-ratio: 4 / 3;
        display: grid;
        place-items: center;
        color: var(--text);
    }

    .caption {
        position: relative;
        padding: 7px 9px 7px;
        background: var(--caption);
        border-top: 1px solid var(--border);
        display: flex;
        flex-direction: column;
        gap: 2px;
    }

    .label {
        font-size: 12.5px;
        font-weight: 600;
        color: var(--text);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        padding-right: 16px;
    }

    .active {
        color: var(--green);
    }

    .sub {
        display: flex;
        justify-content: space-between;
        gap: 6px;
        font-size: 11px;
        color: var(--text-muted);
    }

    .sublabel {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
    }

    .meta {
        flex: none;
        font-family: var(--font-mono);
        font-size: 10.5px;
    }

    .check {
        position: absolute;
        top: 8px;
        right: 8px;
        color: var(--green);
    }
</style>
