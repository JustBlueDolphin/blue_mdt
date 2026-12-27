<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { can } from '$lib/session.svelte.js'
    import { router } from '$lib/router.svelte.js'
    import { ago, dateTime } from '$lib/format.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import { explain } from './common.js'

    let { tab, navigation, select, patients, currentPage = $bindable(1) } = $props()
    let result = $state(null), error = $state(''), busy = $state(false)
    let token = 0

    async function refresh(page = currentPage) {
        const request = ++token
        busy = true
        try {
            const next = await call('medical.icu.list', { page })
            if (request !== token) return
            const last = Math.max(1, Math.ceil(next.total / next.perPage))
            if (next.page > last) return refresh(last)
            currentPage = next.page
            result = { ...next, rows: Array.isArray(next.rows) ? next.rows : [] }
            error = ''
        } catch (err) {
            if (request === token) { result = null; error = explain(err) }
        } finally { if (request === token) busy = false }
    }
    $effect(() => {
        if (router.active !== tab.key) return
        untrack(() => refresh())
        const stop = onPush('medical.icu.changed', () => refresh())
        const policy = onPush('policy.changed', () => { result = null; refresh() })
        const timer = setInterval(() => refresh(), 60000)
        return () => { token++; clearInterval(timer); stop(); policy() }
    })
</script>

<div class="page scroll">
    <header class="card head">
        <h1 class="mr-auto">Intensive care</h1>
        <Button variant="subtle" onclick={() => refresh()} disabled={busy}>Refresh</Button>
        {#if can('medical.icu_admit')}<Button onclick={patients}><Icon name="search" size={15} /> Find patient</Button>{/if}
        {@render navigation()}
    </header>
    <Card title="Current ICU patients" count={result?.total ?? null}>
        {#if error}
            <p class="text-sm text-danger" role="alert">{error}</p>
        {:else if !result}
            <p class="text-sm text-dim">Loading the ICU list…</p>
        {:else}
            {#each result.rows as row (row.id)}
                <button class="row patient text-left" onclick={() => select(row.id)}>
                    <span class="flex min-w-0 items-center gap-3">
                        <Avatar name={row.name} size={38} />
                        <span class="min-w-0 break-words">
                            <span class="text-[15px] font-semibold">{row.name}</span>
                            <span class="sub">{row.id}</span>
                        </span>
                    </span>
                    <span class="min-w-0 break-words">
                        <span class="text-sm font-semibold">Admitted {ago(row.at)}</span>
                        <span class="sub">{dateTime(row.at)}</span>
                        <span class="sub">{row.clinician}</span>
                    </span>
                    <span class="reason min-w-0 break-words">
                        <span class="sub">Admission reason</span>
                        <span class="whitespace-pre-wrap text-sm">{row.reason}</span>
                    </span>
                </button>
            {:else}
                <p class="text-sm text-muted">No current ICU admissions are visible to you.</p>
                {#if can('medical.icu_admit')}
                    <p class="text-sm text-dim">Choose Find patient, open their file and select Admit to ICU.</p>
                {/if}
            {/each}
            {#if result.total > result.perPage}
                <Pagination page={result.page} perPage={result.perPage} total={result.total} onchange={refresh} />
            {/if}
        {/if}
    </Card>
</div>

<style>
    .page { container-type: inline-size; }
    .patient {
        width: 100%;
        display: grid;
        grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr) minmax(0, 2fr) auto;
        gap: 16px;
        align-items: center;
        padding-block: 14px;
    }
    @container (max-width: 760px) {
        .patient { grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr) auto; gap: 8px; }
        .reason { grid-area: 2 / 1 / auto / -1; }
    }
</style>
