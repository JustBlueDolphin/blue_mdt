<script>
    import Icon from '$lib/components/Icon.svelte'
    import { labels } from './access.js'
    let { cell, byRole, busy, choose, inspect, jump, undo } = $props()
    const title = $derived(byRole ? cell.permission.label : cell.role.name)
    const subject = $derived(cell.role.name + ', ' + cell.permission.label)
    const inherited = $derived(cell.source && cell.source !== cell.role.id)
</script>

<div class="rule" class:edited={cell.change} class:conflict={cell.change?.conflict}>
    <div class="what">
        {#if byRole}
            <button class="link" aria-label={'Compare ranks for ' + title} onclick={() => inspect(cell.permission.name)}>
                <span>{title}</span><Icon name="users" size={15} />
            </button>
            <p class="description">{cell.permission.description}</p>
        {:else}
            <button class="link" aria-label={'View permissions for ' + title} onclick={() => jump(cell.role.id)}>
                <span>{title}</span><Icon name="right" size={14} />
            </button>
            <p class="description">Rank {cell.role.rank}{cell.role.admin ? ' · Administrator' : ''}</p>
        {/if}
    </div>
    <div class="decision">
        <span class={cell.state}>{cell.label}</span>
        {#if inherited}
            <button class="source" aria-label={cell.reason + '. Show source for ' + subject} onclick={() => jump(cell.source, cell.permission.name)}>{cell.reason}</button>
        {:else}<span class="source">{cell.reason}</span>{/if}
    </div>
    <div class="choices">
        {#if cell.lock}
            <div class="locked">
                <span class="flex items-center gap-1.5"><Icon name="lock" size={13} />{labels[cell.own]}</span>
                <span class="text-[13px] text-dim">{cell.lock}</span>
            </div>
        {:else}
            <div class="three" role="group" aria-label={subject}>
                {#each Object.entries(labels) as [effect, label]}
                    <button disabled={busy} class={effect} aria-pressed={cell.own === effect} aria-label={label + ' · ' + subject}
                        onclick={() => choose(cell, effect)}>{label}</button>
                {/each}
            </div>
        {/if}
    </div>
    {#if cell.change || cell.overridden || cell.changed}
        <div class="effect">
            {#if cell.change}
                <span>{cell.change.conflict ? 'Conflict' : 'Unsaved'} · {labels[cell.change.from]} → {labels[cell.own]}</span>
                <button disabled={busy} onclick={() => undo(cell.key)} aria-label={'Undo · ' + subject}>Undo</button>
            {:else if cell.changed}
                <span>{cell.previous} → {cell.label} through inheritance</span>
            {/if}
            {#if cell.overridden}<span>A lower rank denies access. Allow cannot override it.</span>{/if}
        </div>
    {/if}
</div>

<style>
    .rule {
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(142px, 20%) 232px;
        gap: 5px 20px;
        align-items: center;
        padding: 11px 17px;
        border-top: 1px solid var(--line);
        font-size: 14px;
    }
    .rule:hover { background: var(--card-hover); }
    .edited { box-shadow: inset 3px 0 var(--tone-amber); }
    .conflict { box-shadow: inset 3px 0 var(--tone-red); }
    .what, .decision, .choices { min-width: 0; overflow-wrap: anywhere; }
    .link { display: inline-flex; gap: 7px; align-items: center; text-align: left; font-weight: 600; font-size: 15px; }
    .link :global(svg) { flex: none; color: var(--text-dim); }
    button.link:hover, button.source:hover, .effect button:hover { text-decoration: underline; color: var(--tone-blue); }
    .description, .source { display: block; font-size: 13px; color: var(--text-muted); text-align: left; line-height: 1.45; }
    .description { margin-top: 2px; }
    button.source { text-decoration: underline dotted; text-underline-offset: 3px; }
    .denied, .allowed, .unset { font-weight: 600; }
    .denied { color: var(--tone-red); }
    .allowed { color: var(--tone-green); }
    .unset { color: var(--text-muted); }
    .three { display: grid; grid-template-columns: 1.16fr 1fr 1fr; gap: 3px; padding: 3px; border-radius: var(--radius); background: var(--well); }
    .three button { height: 30px; color: var(--text-muted); font-weight: 500; border-radius: var(--radius-sm); font-size: 13px; }
    .three button:hover { background: var(--card-hover); color: var(--text); }
    .three [aria-pressed='true'] { color: var(--text); background: var(--chosen); font-weight: 600; }
    .three .grant[aria-pressed='true'] { background: color-mix(in srgb, var(--tone-green) 18%, var(--well)); color: var(--tone-green); }
    .three .deny[aria-pressed='true'] { background: color-mix(in srgb, var(--tone-red) 20%, var(--well)); color: var(--tone-red); }
    .locked { color: var(--text-muted); }
    .effect { grid-column: 1 / -1; display: flex; gap: 12px; flex-wrap: wrap; font-size: 13px; color: var(--tone-amber); }
    .effect button { text-decoration: underline; color: var(--text); }
    @container rules (max-width: 740px) {
        .rule { padding: 11px 13px; grid-template-columns: minmax(0, 1fr) minmax(190px, 47%); gap: 8px; }
        .what { grid-column: 1 / -1; }
        .three button { height: 32px; }
    }
    @container rules (max-width: 368px) {
        .rule { grid-template-columns: minmax(0, 1fr); }
        .decision { display: flex; gap: 10px; align-items: baseline; flex-wrap: wrap; }
    }
</style>
