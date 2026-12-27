<script>
    import Card from '$lib/components/Card.svelte'
    import { labels, money } from './common.js'
    let { rows, title, tone, empty } = $props()
</script>

<Card {title}>
    {#snippet actions()}<span class="text-[13px] text-dim">Last 7 days</span>{/snippet}
    {#each rows as row (row.key)}
        <div class="row text-sm">
            <span class="w-1/3 break-words">{labels[row.key] ?? row.key}</span>
            <div class="min-w-0 flex-1" aria-hidden="true">
                <div class="h-1.5 min-w-px rounded-full" style:width="{row.width}%" style:background="var(--tone-{tone})"></div>
            </div>
            <span class="min-w-[9ch] text-right font-semibold tabular-nums">{money(row.amount)}</span>
        </div>
    {:else}
        <p class="text-sm text-dim">{empty}</p>
    {/each}
</Card>
