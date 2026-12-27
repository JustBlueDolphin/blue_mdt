<script>
    import { Button } from '$kit'
    import Badge from '$lib/components/Badge.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import { validity } from './common.js'

    let { data, edit, personnel } = $props()
    let query = $state('')
    const matches = c => [c.name, c.description, ...c.ranks, ...c.leads.map(o => o.name)]
        .join(' ').toLowerCase().includes(query.trim().toLowerCase())
    const rows = $derived(data.catalog.filter(matches).sort((a, b) => Number(a.archived) - Number(b.archived)
        || Number(!!b.ranks.length) - Number(!!a.ranks.length) || a.name.localeCompare(b.name)))
</script>

<div class="card catalogue">
    <header class="flex flex-wrap items-center gap-3">
        <div class="min-w-0 flex-1 basis-52">
            <h2 class="font-semibold">Certification catalogue</h2>
            <p class="text-[13px] text-muted">Open a roster or select a rank to see its members.</p>
        </div>
        <SearchInput placeholder="Find a certification" bind:value={query} />
        {#if data.can.manage}
            <Button onclick={() => edit('catalog')}><Icon name="plus" size={16} />New certification</Button>
        {/if}
    </header>
    <div class="records">
        {#each rows as item (item.id)}
            {@const ranked = item.ranks.length > 0}
            <div class="definition" class:ranked>
                <div class="min-w-0">
                    <div class="flex flex-wrap items-center gap-3">
                        <strong class="wrap-anywhere">{item.name}</strong>
                        {#if item.archived}<Badge status={{ label: 'Archived', tone: 'grey' }} />{/if}
                        {#if ranked && !item.archived}
                            {#if item.leads.length}
                                <button class="leads" onclick={() => personnel('all', item.id, null, item.ranks.length)}>
                                    <Icon name="shield" size={15} />
                                    <span class="text-muted">{item.leads.length > 1 ? 'Leads' : 'Lead'}</span>
                                    <span class="wrap-anywhere">{item.leads[0].name}{item.leads.length > 1 ? ' +' + (item.leads.length - 1) : ''}</span>
                                </button>
                            {:else}
                                <span class="text-[13px] text-muted">No lead assigned</span>
                            {/if}
                        {/if}
                    </div>
                    {#if item.description}<p class="wrap-anywhere mt-1 whitespace-pre-wrap text-sm text-muted">{item.description}</p>{/if}
                    {#if item.days || !ranked}<p class="sub">{validity(item.days)}</p>{/if}
                </div>
                <div class="counts">
                    {#each [['all', 'Holders', item.holders, 'blue'], ['due', 'Due soon', item.due, 'amber'], ['expired', 'Expired', item.expired, 'red']] as [key, title, n, tone]}
                        {#if !ranked || n || key === 'all'}
                            <button disabled={!n} aria-label={item.name + ' · ' + (ranked && key === 'all' ? 'View roster' : title) + ' ' + n}
                                style="--tone: var(--tone-{tone})" onclick={() => personnel(key, item.id)}>
                                <strong>{n}</strong><span>{ranked && key === 'all' ? 'View roster' : title}</span>
                            </button>
                        {/if}
                    {/each}
                </div>
                {#if data.can.manage || (item.rankLimit && !item.archived)}
                    <div class="flex flex-wrap items-center gap-2">
                        {#if item.rankLimit && !item.archived}
                            <Button variant="subtle" size="sm" onclick={() => edit('enrol', item)}><Icon name="plus" size={14} />Add member</Button>
                        {/if}
                        {#if data.can.manage}<Button variant="subtle" size="sm" onclick={() => edit('catalog', item)}>Edit</Button>{/if}
                    </div>
                {/if}
                {#if ranked}
                    <div class="ladder" role="group" aria-label={item.name + ' ranks'}>
                        {#each item.ranks as _, i}
                            {@const level = item.ranks.length - i}
                            {@const title = item.ranks[level - 1]}
                            {@const n = item.rankCounts[level - 1]}
                            <button disabled={!n} aria-label={item.name + ' · ' + title + ' ' + n}
                                onclick={() => personnel('all', item.id, null, level)}>
                                <span class="wrap-anywhere">{title}</span>
                                <strong>{n}</strong>
                            </button>
                        {/each}
                    </div>
                {/if}
            </div>
        {:else}
            <p class="py-4 text-sm text-muted">
                {#if query}No certifications match this search.
                {:else if data.can.manage}Create a certification, then open a member’s file to issue it.
                {:else}Your department has no certifications yet.{/if}
            </p>
        {/each}
    </div>
</div>

<style>
    .catalogue { flex: 1; min-height: 0; padding: 16px 18px; gap: 12px; }
    .records { overflow-y: auto; container-type: inline-size; }
    .definition { display: flex; flex-wrap: wrap; align-items: center; gap: 9px 16px; padding: 14px 0; border-top: 1px solid var(--line); }
    .definition > div:first-child { flex: 1 1 290px; }
    .leads { display: flex; align-items: center; gap: 5px; font-size: 14px; font-weight: 600; color: var(--tone-blue); }
    .leads:hover { text-decoration: underline; }
    .ladder { flex: 1 1 100%; display: flex; flex-wrap: wrap; gap: 2px; background: var(--line); overflow: hidden; border-radius: var(--radius-sm); }
    .ladder button { display: flex; flex: 1 1 130px; justify-content: space-between; align-items: center; text-align: left; gap: 8px; padding: 8px 12px; font-weight: 600; font-size: 13px; background: var(--well); }
    .ladder button:enabled:hover { background: var(--chosen); }
    .ladder button:disabled { color: var(--text-muted); }
    .ladder button:enabled strong { color: var(--tone-blue); }
    .ladder strong { font-variant-numeric: tabular-nums; font-size: 14px; }
    .counts { display: flex; gap: 6px; }
    .counts button { display: grid; gap: 3px; min-width: 82px; padding: 6px; font-size: 13px; color: var(--text-muted); border-radius: var(--radius-sm); }
    .counts button:enabled:hover { background: var(--card-hover); }
    .counts strong { font-weight: 700; font-size: 18px; font-variant-numeric: tabular-nums; color: var(--tone); }
    .counts button:disabled strong { color: var(--text-dim); }
    @container (max-width: 760px) {
        .definition > div:first-child { flex-basis: 100%; }
        .counts button { min-width: 61px; }
        .ladder button { flex-basis: 42%; }
    }
    @container (max-width: 420px) {
        .ladder button { flex-basis: 100%; }
    }
    :global(.narrow) .catalogue { flex: none; }
</style>
