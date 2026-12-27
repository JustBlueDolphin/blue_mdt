<script>
    // Sets the viewer's own unit status (units.setStatus). Off duty can't pick an on-duty status.
    import { call, errorText } from '../api.js'
    import { config } from '../config.js'
    import { session } from '../session.svelte.js'
    import { toast } from '../ui.svelte.js'

    let { compact = false } = $props()

    async function set(value) {
        if (value === session.me?.status) return
        try {
            session.me.status = await call('units.setStatus', { status: value })
        } catch (err) {
            toast(errorText(err), 'error')
        }
    }
</script>

<div class="statuses grid gap-1.5" class:compact class:grid-cols-5={!compact} class:grid-cols-1={compact}>
    {#each config.statuses as s (s.value)}
        <button
            class="status"
            class:on={session.me?.status === s.value}
            style="--tone: var(--tone-{s.tone})"
            disabled={!session.me?.onduty && s.value !== 'offduty'}
            onclick={() => set(s.value)}
        >
            <span class="size-2.5 flex-none rounded-full" style="background: var(--tone)"></span>
            {s.label}
        </button>
    {/each}
</div>

<style>
    :global(.narrow) .statuses:not(.compact) { grid-template-columns: repeat(auto-fit, minmax(112px, 1fr)); }

    .status {
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 8px;
        height: 38px;
        padding: 0 10px;
        border-radius: var(--radius-sm);
        font-size: 14px;
        font-weight: 600;
        white-space: nowrap;
        color: var(--text-muted);
    }

    .status:hover:not(:disabled, .on) {
        background: var(--surface-hover);
        color: var(--text);
    }

    .status.on {
        background: #1c3854;
        color: #fff;
    }

    .status:disabled {
        opacity: 0.4;
    }
</style>
