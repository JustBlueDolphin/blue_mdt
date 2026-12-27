<script>
    import { money } from '$lib/format.js'
    import Card from '$lib/components/Card.svelte'
    import { roles } from './negotiations.js'

    let { outcome } = $props()
</script>

<Card title="Sentence terms">
    <dl class="values">
        <div><dt>Plea deal</dt><dd>{outcome.deal?.name ?? 'None'}</dd></div>
        <div><dt>Processed by</dt><dd>{outcome.officer || 'Unknown'}</dd></div>
        {#if outcome.deal}
            <div><dt>Jail multiplier</dt><dd>{outcome.deal.time}×</dd></div>
            <div><dt>Fine multiplier</dt><dd>{outcome.deal.fine}×</dd></div>
        {/if}
        <div><dt>Parole (RP)</dt><dd>{outcome.parole} months</dd></div>
        <div><dt>Points (RP)</dt><dd>{outcome.points}</dd></div>
    </dl>
    {#if outcome.note}
        <div class="min-w-0">
            <p class="label">Negotiation notes</p>
            <p class="text-sm whitespace-pre-line wrap-anywhere">{outcome.note}</p>
        </div>
    {/if}
    {#if outcome.deal || outcome.reduction}
        <p class="text-[13px] text-muted">Before the {outcome.deal ? 'plea deal' : 'reduction'} · {money(outcome.before.fine)} and {outcome.before.jail} months</p>
    {/if}
    {#each outcome.lines as line (line.id)}
        <div class="row">
            <div class="min-w-0 flex-1">
                <p class="text-sm font-semibold">{line.code} · {roles[line.role]} {line.factor}×{line.edited ? ' · Adjusted' : ''}</p>
                <p class="sub">
                    <span>{line.title}{line.count > 1 ? ` ×${line.count}` : ''}</span>
                    <span>{money(line.fine)}</span><span>{line.jail} months</span>
                    <span>{line.parole} months parole</span><span>{line.points} points</span>
                    <span>{line.licencePoints} licence points</span>
                </p>
            </div>
        </div>
    {/each}
</Card>
