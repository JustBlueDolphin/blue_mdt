<script>
    import { Button } from '$kit'
    import { trainingCall, trainingDepartment } from './scope.js'
    const police = $derived(trainingDepartment()?.type === 'police')
    import Avatar from '$lib/components/Avatar.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import { problem } from './common.js'

    let { department, unit, choose } = $props()
    let search = $state('')
    let query = $state('')
    let page = $state(1)
    let data = $state(null)
    let error = $state('')
    let attempt = $state(0)
    function find(term) {
        query = term.trim().slice(0, 64)
        page = 1
    }

    $effect(() => {
        let current = true
        attempt
        data = null
        error = ''
        trainingCall('overview', { department, eligibleFor: unit.id, query, page, perPage: 5 }).then(next => {
            if (!current) return
            if (next.page > 1 && !next.rows.length) { page = 1; return }
            data = next
        }).catch(e => { if (current) error = problem(e) })
        return () => { current = false }
    })
</script>

<p class="wrap-anywhere text-sm text-muted">Choose a member below your job grade who does not already hold {unit.name}.</p>
<SearchInput placeholder={police ? 'Find an eligible officer' : 'Find an eligible member'} bind:value={search} delay={180} onsearch={find} />
{#if error}
    <p role="alert" class="text-sm text-danger">{error}</p>
    <div><Button variant="subtle" onclick={() => attempt++}>Try again</Button></div>
{:else if !data || search.trim().slice(0, 64) !== query}
    <p role="status" class="py-3 text-sm text-muted">Finding members…</p>
{:else}
    <div class="choices">
        {#each data.rows as officer (officer.citizenid)}
            <button type="button" onclick={() => choose(officer)}>
                <Avatar src={officer.photo} name={officer.name} size={34} />
                <span class="min-w-0 flex-1">
                    <strong class="block truncate">{officer.name}</strong>
                    <span class="sub">{#if officer.jobTitle}<span>{officer.jobTitle}</span>{/if}<span>{officer.callsign || officer.citizenid}</span></span>
                </span>
                <Icon name="right" size={16} />
            </button>
        {:else}
            <p role="status" class="py-3 text-sm text-muted">{query ? 'No eligible members match this search.' : 'No eligible members to add.'}</p>
        {/each}
    </div>
    {#if data.total > data.perPage}<Pagination {page} total={data.total} perPage={data.perPage} onchange={value => page = value} />{/if}
{/if}

<style>
    .choices button { width: 100%; display: flex; align-items: center; gap: 12px; padding: 9px 10px; font-size: 14px; text-align: left; border-radius: var(--radius-sm); }
    .choices button:hover { background: var(--card-hover); }
</style>
