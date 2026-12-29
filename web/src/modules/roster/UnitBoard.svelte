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
        gap: 16px;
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
        gap: 10px;
        padding: 15px 17px;
        font-size: 20px;
        font-weight: 650;
        letter-spacing: -.02em;
        line-height: 1.3;
    }
    h2::before {
        content: '';
        width: 12px;
        height: 12px;
        border-radius: 50%;
        background: var(--dot, var(--text-muted));
    }
    h2 span { color: var(--text-dim); font-size: 16px; font-weight: 600; }
    .units {
        display: flex;
        flex-direction: column;
        gap: 9px;
        min-height: 0;
        overflow-y: auto;
        padding: 2px 9px 10px;
        scrollbar-width: thin;
    }
    .unit {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr) auto;
        align-items: center;
        flex: none;
        gap: 5px 13px;
        padding: 13px 15px;
        border: 1px solid var(--line);
        border-radius: var(--radius-sm);
        background: var(--card);
        text-align: left;
    }
    .unit:hover, .unit:focus-visible { border-color: var(--accent-light); background: var(--card-hover); }
    .unit:focus-visible { outline-offset: -2px; }
    .identity { display: flex; flex-direction: column; gap: 2px; overflow-wrap: anywhere; font-size: 15px; }
    strong { font-size: 19px; letter-spacing: .007em; line-height: 1.15; }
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
        .unit { grid-template-columns: auto minmax(0, 1fr); padding: 11px; column-gap: 10px; }
        .radio { grid-column: 2; max-width: none; }
        h2 { font-size: 17px; padding: 12px 10px; gap: 8px; }
        h2::before { width: 9px; height: 9px; }
        strong { font-size: 17px; }
    }
    @container lane (max-width: 225px) {
        .unit { grid-template-columns: minmax(0, 1fr); }
        .radio { grid-column: 1; }
    }
    @container roster (max-width: 900px) {
        .board { gap: 10px; }
    }
    @container roster (max-width: 695px) {
        .board { display: flex; flex-direction: column; overflow-y: auto; }
        .lane { flex: none; }
        .units { overflow: visible; }
        footer { font-size: 13px; }
    }
    @media (max-height: 795px) {
        .unit { padding-block: 10px; }
        h2 { padding-block: 12px; }
    }
</style>
