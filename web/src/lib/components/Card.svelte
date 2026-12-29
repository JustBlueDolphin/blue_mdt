<script>
    // A section of a page in its own box: the title inside (it folds the box), what you can do at the right, then
    // the content.
    //   <Card title="Evidence" count={3} open={canEdit || count > 0}>{#snippet actions()}…{/snippet} … </Card>
    // class="fill" gives it the height that is left in its column (a document, a long list).
    import Icon from './Icon.svelte'

    let { title, count = null, open = $bindable(true), actions = null, class: className = '', children } = $props()
</script>

<section class="card {open ? className : ''}">
    <header>
        <button type="button" class="title" title={title} onclick={() => (open = !open)} aria-expanded={open}>
            <h2>{title}</h2>
            {#if count !== null}<span class="count">{count}</span>{/if}
        </button>
        {#if open}{@render actions?.()}{/if}
        <button type="button" class="fold" class:open tabindex="-1" aria-hidden="true" onclick={() => (open = !open)}><Icon name="right" size={14} /></button>
    </header>
    {#if open}<div class="content">{@render children?.()}</div>{/if}
</section>

<style>
    header {
        display: flex;
        align-items: center;
        gap: 6px;
        min-height: 46px;
        padding: 4px 10px 4px 16px;
    }

    header:has(.fold.open) {
        box-shadow: inset 0 -1px var(--line);
    }

    .title {
        display: flex;
        min-width: 0;
        flex: 1;
        align-items: center;
        gap: 8px;
        align-self: stretch;
        text-align: left;
    }

    h2 {
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        font-size: 15px;
        font-weight: 600;
        line-height: 1.5;
        color: var(--text);
    }

    .count {
        font-size: 14px;
        font-weight: 600;
        color: var(--text-dim);
    }

    .fold {
        display: grid;
        flex: none;
        place-items: center;
        width: 24px;
        height: 28px;
        color: var(--text-dim);
        opacity: 0;
    }

    /* Shown when it is folded, or when the mouse or the keyboard is on it. */
    .fold:not(.open),
    header:is(:hover, :focus-within) .fold {
        opacity: 1;
    }

    .fold :global(svg) {
        transition: transform 140ms var(--ease);
    }

    .fold.open :global(svg) {
        transform: rotate(90deg);
    }

    header:hover .fold {
        color: var(--text);
    }

    /* The first row and editor already supply their own inset. */
    .content:has(> :global(.row):first-child, > :global(.paper):first-child) {
        padding-top: 4px;
    }

    .content {
        display: flex;
        min-height: 0;
        flex: 1;
        flex-direction: column;
        gap: 12px;
        padding: 12px 16px 16px;
    }
</style>
