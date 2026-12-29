<script>
    import Avatar from '$lib/components/Avatar.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { unitLanes } from './roster.js'

    let { rows, onopen, onlist, dutyLabel } = $props()
    const groups = $derived(unitLanes(rows))
    const sharing = $derived(rows.length - groups.unshared)
</script>

<div class="board" style:--columns={groups.lanes.length}>
    {#each groups.lanes as lane (lane.id)}
        <section class="lane" data-lane={lane.id} aria-label={lane.title}>
            <h2>{lane.title} <span>{lane.entries.length}</span></h2>
            <div class="units">
                {#each lane.entries as row (row.key)}
                    <button class="unit" onclick={() => onopen(row)}>
                        <Avatar name={row.name} src={row.canOpen ? row.photo : null} size={42} />
                        <span class="identity">
                            <strong>{row.callsign || row.name}</strong>
                            {#if row.callsign}{row.name}{/if}
                            <small>{row.department.short} · {row.jobTitle ?? row.role ?? 'Member'}</small>
                        </span>
                        <span class="radio">{@render dutyLabel(row)}</span>
                    </button>
                {:else}
                    <p class="empty">No units {lane.title.toLowerCase()}</p>
                {/each}
            </div>
        </section>
    {/each}
</div>
<footer>
    <span>
        {#if rows.length}
            {sharing} {sharing === 1 ? 'unit' : 'units'} sharing radio status{#if groups.unshared} · {groups.unshared} on duty without shared status{/if}
        {:else}
            No staff on duty
        {/if}
    </span>
    <button onclick={() => onlist(rows.length ? 'on' : '')}>
        {rows.length ? 'View on-duty list' : 'View all staff'} <Icon name="right" size={15} />
    </button>
</footer>

<style>
    .board {
        display: grid;
        flex: 1;
        min-height: 180px;
        grid-template-columns: repeat(var(--columns), minmax(0, 1fr));
        grid-template-rows: minmax(0, 1fr);
        gap: var(--column-gap);
    }
    .lane {
        container: lane / inline-size;
        display: flex;
        min-height: 0;
        flex-direction: column;
        border: 1px solid var(--line);
        border-radius: var(--radius);
        background: var(--well);
    }
    [data-lane=available] { --dot: var(--tone-green); }
    [data-lane=responding] { --dot: var(--tone-amber); }
    [data-lane=busy] { --dot: var(--tone-red); }
    h2 {
        display: flex;
        align-items: center;
        gap: 8px;
        padding: 12px 16px;
        font-size: 16px;
        font-weight: 600;
        letter-spacing: -.01em;
        line-height: 1.3;
    }
    h2::before {
        content: '';
        width: 10px;
        height: 10px;
        border-radius: 50%;
        background: var(--dot, var(--text-muted));
    }
    h2 span { color: var(--text-dim); font-size: 14px; font-variant-numeric: tabular-nums; }
    .units {
        display: flex;
        flex-direction: column;
        gap: 8px;
        min-height: 0;
        overflow-y: auto;
        padding: 4px 8px 8px;
        scrollbar-width: thin;
    }
    .unit {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr) auto;
        align-items: center;
        flex: none;
        gap: 4px 12px;
        padding: 12px;
        border: 1px solid var(--line);
        border-radius: var(--radius-sm);
        background: var(--card);
        text-align: left;
    }
    .unit:hover, .unit:focus-visible { border-color: var(--accent-light); background: var(--card-hover); }
    .unit:focus-visible { outline-offset: -2px; }
    .identity { display: flex; flex-direction: column; gap: 2px; overflow-wrap: anywhere; font-size: 14px; }
    strong { font-size: 16px; letter-spacing: -.01em; line-height: 1.25; }
    small, .empty, footer { color: var(--text-dim); }
    small { font-size: 13px; }
    .radio { max-width: 118px; }
    .empty { padding: 18px 10px; font-size: 14px; }
    footer, footer button { display: flex; align-items: center; }
    footer { flex-wrap: wrap; justify-content: space-between; gap: 5px 12px; font-size: 14px; }
    footer button {
        min-height: 30px;
        gap: 4px;
        color: var(--accent-light);
        font-weight: 650;
    }
    footer button:hover { text-decoration: underline; }
    @container lane (max-width: 345px) {
        .unit { grid-template-columns: auto minmax(0, 1fr); padding: 8px; column-gap: 8px; }
        .radio { grid-column: 2; max-width: none; }
        h2 { padding: 12px; }
        h2::before { width: 9px; height: 9px; }
    }
    @container lane (max-width: 225px) {
        .unit { grid-template-columns: minmax(0, 1fr); }
        .radio { grid-column: 1; }
    }
    @container roster (max-width: 695px) {
        .board { display: flex; flex-direction: column; overflow-y: auto; }
        .lane { flex: none; }
        .units { overflow: visible; }
        footer { font-size: 13px; }
    }
    @media (max-height: 795px) {
        .unit { padding-block: 8px; }
        h2 { padding-block: 8px; }
    }
</style>
