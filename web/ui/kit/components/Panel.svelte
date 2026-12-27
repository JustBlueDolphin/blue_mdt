<script>
    let { title = null, subtitle = null, actions, footer, class: className = '', children } = $props()
</script>

<section class="panel {className}">
    {#if title || actions}
        <header>
            <div class="titles">
                {#if title}<h1>{title}</h1>{/if}
                {#if subtitle}<p>{subtitle}</p>{/if}
            </div>
            {#if actions}
                <div class="actions">{@render actions()}</div>
            {/if}
        </header>
    {/if}

    <div class="body">
        {@render children?.()}
    </div>

    {#if footer}
        <footer>{@render footer()}</footer>
    {/if}
</section>

<style>
    .panel {
        position: relative;
        background: var(--window);
        backdrop-filter: var(--blur);
        -webkit-backdrop-filter: var(--blur);
        box-shadow: var(--frame);
        border-radius: var(--radius);
        display: flex;
        flex-direction: column;
        min-height: 0;
        overflow: hidden;
        animation: enter 0.2s var(--ease);
    }

    header {
        display: flex;
        align-items: center;
        gap: 12px;
        padding: 16px 18px 14px;
        border-bottom: 1px solid var(--border);
    }

    .titles {
        flex: 1;
        min-width: 0;
    }

    h1 {
        font-family: var(--font-display);
        font-size: 18px;
        font-weight: 700;
        letter-spacing: -0.015em;
        line-height: 1.2;
        color: var(--text);
    }

    p {
        margin-top: 4px;
        font-size: 13px;
        color: var(--text-muted);
    }

    .actions {
        display: flex;
        gap: 8px;
    }

    .body {
        flex: 1;
        min-height: 0;
        padding: 14px 18px 16px;
        display: flex;
        flex-direction: column;
        gap: 12px;
    }

    footer {
        display: flex;
        align-items: center;
        gap: 8px;
        padding: 11px 16px;
        background: rgba(0, 0, 0, 0.2);
        border-top: 1px solid var(--border);
    }

    @keyframes enter {
        from {
            opacity: 0;
            transform: translateY(6px) scale(0.99);
        }
    }
</style>
