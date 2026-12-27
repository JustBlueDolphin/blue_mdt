<script>
    import { dismiss, ui } from '../ui.svelte.js'

    const TONES = { info: 'var(--select)', success: 'var(--tone-green)', error: 'var(--tone-red)' }
</script>

<div class="toasts pointer-events-none fixed right-20 bottom-8 z-50 flex w-84 flex-col gap-2" aria-live="polite">
    {#each ui.toasts as t (t.id)}
        <button class="toast pointer-events-auto" style="border-left-color: {TONES[t.tone]}" onclick={() => dismiss(t.id)}>{t.text}</button>
    {/each}
</div>

<style>
    .toasts {
        zoom: var(--scale);
    }

    /* Leave the review and save controls usable during a sequence of staff changes. */
    :global(body:has([data-mdt-page="permissions"]:not(.hidden) .access-panel footer)) .toasts {
        bottom: 84px;
    }

    .toast {
        padding: 12px 15px;
        border-left: 4px solid;
        border-radius: var(--radius-sm);
        background: var(--pop);
        box-shadow: var(--frame-sm);
        text-align: left;
        font-size: 14px;
        font-weight: 500;
        color: var(--text);
        animation: slide 0.18s var(--ease);
    }

    @keyframes slide {
        from {
            opacity: 0;
            transform: translateX(16px);
        }
    }
</style>
