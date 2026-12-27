<script>
    import { Button } from '$kit'
    import { consumeIntent, open } from '$lib/router.svelte.js'
    import { getPage } from '$lib/registry.js'
    import { session } from '$lib/session.svelte.js'
    import { byCode, certificateDraft, certLabel, matchService, savedCertification, serviceFor } from '$lib/services.js'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import ServiceSelect from '$lib/components/ServiceSelect.svelte'

    // Standalone in the directory, or embedded in a private training page.
    // Only the latter has an authorised catalogue and a handler for drafts.
    let { tab = null, code = $bindable(null), data = null, edit = null, personnel = null } = $props()
    const home = $derived(session.me?.departments?.find(d => d.primary))
    const training = $derived(getPage('pd') ?? getPage('staff'))
    const own = $derived(matchService(home))
    const service = $derived(byCode(code) ?? own ?? serviceFor(home))
    const compatible = $derived(home && home.type === service.type)
    const local = $derived(compatible ? data : null)
    const prefixes = $derived(service.ranks.some(row => row[1]))
    const rankTitle = $derived(service.posts === 'positions' ? 'Positions' : service.posts ? 'Suggested roles' : 'Ranks')
    const certTitle = $derived(service.short === 'SAMA' ? 'Specialties' : service.suggestedCerts ? 'Training suggestions' : 'Certifications')
    let query = $state('')
    const term = $derived(query.trim().toLowerCase())
    const match = row => row.join(' ').toLowerCase().includes(term)
    const ranks = $derived(service.ranks.filter(match))
    const certs = $derived(service.certs.filter(([name, requirement]) => match([certLabel(name), requirement])))
    let scroll = $state()

    function choose(next) {
        code = next
        query = ''
        if (scroll) scroll.scrollTop = 0
    }
    $effect(() => {
        if (!tab) return
        const link = consumeIntent(tab.key)
        if (link?.guide) choose(link.guide)
    })
</script>

<div class="guide" class:page={!!tab}>
    {#if tab}
        <header class="card head">
            <div class="flex-1">
                <h1>Department guide</h1>
                <div class="facts">Reference ranks, callsign prefixes and training requirements</div>
            </div>
            <Button variant="subtle" onclick={() => open('roster')}>Staff roster</Button>
        </header>
    {/if}
    <div class="controls">
        <div class="selector"><ServiceSelect value={service.short} onchange={choose} /></div>
        {#if own && own !== service}
            <Button size="sm" variant="subtle" onclick={() => choose(own.short)}>My department</Button>
        {/if}
        <SearchInput class="finder" placeholder="Find a rank or certification" bind:value={query} />
    </div>
    <div class="scroller" bind:this={scroll}>
        <div class="summary">
            <div class="flex-1 min-w-0">
                <h2>{service.name}</h2>
                <p>{service.summary}</p>
            </div>
            {#if tab && training && compatible}
                <Button variant="subtle" onclick={() => open(training.id, { guide: service.short })}>{home.short} training</Button>
            {/if}
        </div>
        <div class="columns">
            <section class="card">
                <h3>{rankTitle} <span>{ranks.length}</span></h3>
                {#if ranks.length}
                    <table aria-label={rankTitle}>
                        <thead><tr><th>Title</th>{#if prefixes}<th class="prefix">Callsign prefix</th>{/if}</tr></thead>
                        <tbody>
                            {#each ranks as [title, prefix] (title)}
                                <tr><td>{title}</td>{#if prefixes}<td class="prefix">{prefix ?? '—'}</td>{/if}</tr>
                            {/each}
                        </tbody>
                    </table>
                {:else}
                    <p class="empty">No matching titles.</p>
                {/if}
                <p class="note">Reference only. The department’s job grades, pay and permissions stay separate.</p>
            </section>
            <section class="card">
                <h3>{certTitle} <span>{certs.length}</span></h3>
                {#if certs.length}
                    <table aria-label={certTitle}>
                        <thead><tr>
                            <th>{service.short === 'SAMA' ? 'Specialty' : 'Training'}</th>
                            <th>{service.suggestedCerts ? 'For' : 'Requirement'}</th>
                            {#if local}<th class="action">{home.short}</th>{/if}
                        </tr></thead>
                        <tbody>
                            {#each certs as cert (cert[0])}
                                {@const saved = savedCertification(local?.catalog, cert[0])}
                                <tr>
                                    <td>{certLabel(cert[0])}</td><td>{cert[1]}</td>
                                    {#if local}
                                        <td class="action">
                                            {#if saved?.archived}
                                                <span>Archived</span>
                                            {:else if saved}
                                                <button aria-label={'View ' + saved.name + ' members'} onclick={() => personnel('all', saved.id)}>Members</button>
                                            {:else if local.can.manage}
                                                <button aria-label={'Add ' + cert[0] + ' to ' + home.short} onclick={() => edit('catalog', null, certificateDraft(cert))}>Add</button>
                                            {:else}
                                                <span>—</span>
                                            {/if}
                                        </td>
                                    {/if}
                                </tr>
                            {/each}
                        </tbody>
                    </table>
                {:else}
                    <p class="empty">No matching training.</p>
                {/if}
                {#if local?.can.manage}
                    <p class="note">Add opens an editable draft for {home.short}. Check eligibility before issuing a certification.</p>
                {:else if data && !compatible}
                    <p class="note">This service is outside your department type. You can browse its requirements here.</p>
                {:else}
                    <p class="note">Check with your department for current training and eligibility rules.</p>
                {/if}
            </section>
        </div>
    </div>
</div>

<style>
    .guide { display: flex; flex: 1; flex-direction: column; min-height: 0; min-width: 0; gap: 12px; container-type: inline-size; }
    .controls, .summary { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .selector { flex: 1 1 320px; max-width: 480px; min-width: 0; }
    .controls :global(.finder) { width: min(300px, 100%); margin-left: auto; }
    .scroller { flex: 1; overflow-y: auto; min-height: 0; padding-right: 4px; }
    .summary { margin: 3px 0 14px; }
    h2 { font-weight: 600; font-size: 18px; }
    p, h3 span { color: var(--text-muted); font-size: 13.5px; line-height: 1.45; }
    h3 { padding: 14px 16px 10px; font-size: 16px; font-weight: 600; }
    h3 span { margin-left: 5px; font-weight: 400; }
    .columns { display: grid; align-items: start; grid-template-columns: minmax(0, 4fr) minmax(0, 6fr); gap: 14px; }
    .guide table { min-width: 0; width: 100%; text-align: left; border-collapse: collapse; }
    th, td { font-size: 14px; padding: 9px 16px; border-bottom: 1px solid var(--line); overflow-wrap: anywhere; }
    th { position: sticky; top: 0; z-index: 1; font-size: 13px; font-weight: 500; background: var(--well); }
    tr { scroll-margin-top: 44px; }
    th, td:nth-child(2), td span { color: var(--text-muted); }
    .prefix, .action { text-align: right; }
    td.prefix { color: var(--tone-blue); font-family: var(--font-mono); }
    tbody tr:hover { background: var(--card-hover); }
    .action button { padding: 4px 7px; margin: -4px -7px; font-weight: 600; color: var(--tone-blue); border-radius: var(--radius-sm); }
    .action button:hover, .action button:focus-visible { background: var(--chosen); color: var(--text); }
    .empty, .note { padding: 12px 16px; }
    @container (max-width: 830px) {
        .columns { grid-template-columns: minmax(0, 1fr); }
        .controls :global(.finder) { margin-left: 0; flex: 1 1 210px; }
        .selector { max-width: none; }
        th, td { padding: 8px 10px; font-size: 13px; }
        .summary > div { flex-basis: 200px; }
    }
    :global(.narrow) .guide { flex: 1 0 auto; }
    :global(.narrow) .guide .scroller { flex: auto; overflow-y: visible; }
    :global(.narrow) .guide.page { flex: 1 1 auto; overflow-y: auto; }
</style>
