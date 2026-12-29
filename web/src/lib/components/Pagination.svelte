<script>
    import Icon from './Icon.svelte'
    import { quantity } from '../format.js'

    let { page = 1, perPage = 25, total = 0, onchange } = $props()

    const pages = $derived(Math.max(1, Math.ceil(total / perPage)))
    const first = $derived(total === 0 ? 0 : (page - 1) * perPage + 1)
    const last = $derived(Math.min(total, page * perPage))
</script>

<div class="flex flex-wrap items-center justify-between gap-2 px-1 text-[13px] font-medium text-muted">
    <span aria-live="polite">{total === 0 ? 'Nothing to show' : pages === 1 ? quantity(total, 'result') : `${first}–${last} of ${total}`}</span>
    {#if pages > 1}<div class="flex items-center gap-1">
        <button type="button" class="pager" aria-label="Previous page" disabled={page <= 1} onclick={() => onchange?.(page - 1)}><Icon name="left" size={14} /></button>
        <span class="min-w-20 text-center text-text">Page {page} of {pages}</span>
        <button type="button" class="pager" aria-label="Next page" disabled={page >= pages} onclick={() => onchange?.(page + 1)}><Icon name="right" size={14} /></button>
    </div>{/if}
</div>

<style>
    .pager {
        display: grid;
        place-items: center;
        width: 32px;
        height: 32px;
        border-radius: var(--radius-sm);
        background: var(--card-hover);
        color: var(--text);
    }

    .pager:hover:not(:disabled) {
        background: var(--chosen);
    }

    .pager:disabled {
        opacity: 0.35;
    }
</style>
