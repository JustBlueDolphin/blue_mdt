<script>
    import Icon from '$lib/components/Icon.svelte'
    import { labels } from './access.js'

    let { cell, byRole, busy, choose, inspect, jump, undo } = $props()
    let expanded = $state(false)
    const name = $derived(cell.permission.label || cell.permission.name)
    const subject = $derived(cell.role.name + ', ' + name)
    const title = $derived(byRole ? name : cell.role.name)
    const previous = $derived(cell.change?.conflict ? cell.change.current : cell.change?.from)
</script>

<div class="rule" class:edited={!!cell.change} class:conflict={cell.change?.conflict}>
    <div class="what">
        {#if byRole}
            <button class="title" aria-label={'Details for ' + title} aria-expanded={expanded}
                title={cell.permission.description} onclick={() => expanded = !expanded}>
                <span>{title}</span><Icon name={expanded ? 'down' : 'right'} size={13} />
            </button>
        {:else}
            <button class="title" aria-label={'View permissions for ' + title} onclick={() => jump(cell.role.id)}>
                <span>{title}</span><Icon name="right" size={13} />
            </button>
        {/if}
        <div class="decision">
            <span class={cell.state}>{cell.label}</span>
            {#if cell.source === 'everyone'}
                <button class="source" aria-label={'Show Everyone grants for ' + subject} onclick={() => jump(cell.source, cell.permission.name)}>{cell.reason}</button>
            {:else}
                <span>{cell.reason}</span>
            {/if}
        </div>
    </div>
    {#if cell.lock}
        <div class="locked" title={cell.lock}>
            <Icon name="lock" size={13} />
            <span>{labels[cell.own]}</span>
            <span class="sr-only">{cell.lock}</span>
        </div>
    {:else}
        <div class="three" role="group" aria-label={subject}>
            {#each Object.entries(labels) as [effect, label]}
                <button disabled={busy} class={effect} aria-pressed={cell.own === effect} aria-label={label + ' · ' + subject}
                    onclick={() => choose(cell, effect)}>{label}</button>
            {/each}
        </div>
    {/if}
    {#if cell.change}
        <div class="effect">
            <span>{cell.change.conflict ? 'Conflict' : 'Unsaved'} · {labels[previous]} → {labels[cell.own]}</span>
            <button disabled={busy} onclick={() => undo(cell.key)} aria-label={'Undo · ' + subject}>Undo</button>
        </div>
    {/if}
    {#if byRole && expanded}
        <div class="explanation">
            <p>{cell.permission.description || cell.permission.name}</p>
            {#if cell.lock}<p>{cell.lock}</p>{/if}
            <button class="compare" aria-label={'Compare roles for ' + title} onclick={() => inspect(cell.permission.name)}>
                <Icon name="users" size={14} />Compare roles
            </button>
        </div>
    {:else if cell.lock && !byRole}
        <p class="explanation">{cell.lock}</p>
    {/if}
</div>

<style>
    .rule {
        display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 6px 12px; align-items: center;
        min-width: 0; padding: 10px 14px; border-top: 1px solid var(--line);
        font-size: 14px;
    }
    .rule:hover, .rule:focus-within { background: var(--card-hover); }
    .edited { box-shadow: inset 3px 0 var(--tone-amber); }
    .conflict { box-shadow: inset 3px 0 var(--tone-red); }
    .what { min-width: 0; overflow-wrap: anywhere; }
    .title, .compare, .decision, .locked, .effect { display: flex; align-items: center; gap: 6px; }
    .title { text-align: left; font-weight: 600; line-height: 1.35; max-width: 100%; }
    .title :global(svg) { flex: none; color: var(--text-dim); }
    .title:hover, .source:hover, .effect button:hover, .compare:hover { color: var(--tone-amber); }
    .decision, .locked, .effect, .explanation { font-size: 13px; line-height: 1.4; color: var(--text-muted); }
    .decision { margin-top: 2px; gap: 3px 8px; flex-wrap: wrap; }
    .decision > :first-child { font-weight: 600; }
    .decision > :first-child::after { content: '·'; margin-left: 8px; color: var(--text-dim); }
    .source { text-decoration: underline dotted; text-underline-offset: 3px; }
    .denied, .conflict .effect { color: var(--tone-red); }
    .allowed { color: var(--tone-green); }
    .three {
        display: grid; grid-template-columns: 1.15fr 1fr .9fr; padding: 3px; border-radius: var(--radius);
        gap: 2px; width: 180px; max-width: 100%; background: var(--well);
    }
    .three button {
        min-height: 28px; font-size: 13px; font-weight: 500; color: var(--text-muted); border-radius: var(--radius-sm);
    }
    .three button:hover:not(:disabled) { background: var(--card-hover); color: var(--text); }
    .three [aria-pressed='true'] { background: var(--chosen); color: var(--text); font-weight: 600; }
    .three .grant[aria-pressed='true'] { background: color-mix(in srgb, var(--tone-green) 17%, var(--well)); color: var(--tone-green); }
    .three .deny[aria-pressed='true'] { background: color-mix(in srgb, var(--tone-red) 17%, var(--well)); color: var(--tone-red); }
    .locked { justify-content: flex-end; }
    .effect, .explanation { grid-column: 1 / -1; overflow-wrap: anywhere; }
    .effect { flex-wrap: wrap; gap: 4px 12px; color: var(--tone-amber); }
    .effect button { text-decoration: underline; text-underline-offset: 2px; color: var(--text); }
    .explanation { display: grid; justify-items: start; gap: 5px; }
    .compare { min-height: 26px; color: var(--text); font-weight: 600; }
    @container rules (min-width: 924px) {
        .rule:nth-child(even) { border-left: 1px solid var(--line); }
    }
    @container rules (max-width: 440px) {
        .rule { padding: 10px 12px; grid-template-columns: minmax(0, 1fr); }
        .three { width: 100%; }
        .three button { min-height: 32px; }
        .locked { justify-content: flex-start; }
    }
</style>
