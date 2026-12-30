<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { router } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import { recordError } from './common.js'

    let { id, tabKey, draft } = $props()
    const showUpdates = $derived(session.me?.dispatch?.syncUpdates !== false)
    let rows = $state.raw(null)
    let total = $state(0)
    let error = $state('')
    let retry = $state(0)

    // Keep the narrative editor mounted. Only the foreground report polls,
    // with one request at a time and no response carried into another session.
    $effect(() => {
        session.generation
        retry
        const reportId = id
        rows = null
        error = ''
        if (router.active !== tabKey || (!showUpdates && !(draft && session.me?.dispatch?.shareReports !== false))) return
        let active = true, timer
        async function refresh() {
            try {
                const result = await call('records.reports.dispatch', { id: reportId })
                if (!active) return
                rows = Array.isArray(result.updates) ? result.updates.slice().reverse() : []
                total = result.total ?? rows.length
                error = ''
                if (result.closed) return
            } catch (err) {
                if (!active) return
                rows = null
                error = recordError(err) ?? errorText(err)
                if (['restricted', 'no_permission', 'dispatch_disabled', 'off_duty', 'not_found'].includes(err.code)) return
            }
            timer = setTimeout(refresh, 10000)
        }
        refresh()
        return () => { active = false; clearTimeout(timer) }
    })
</script>

{#if showUpdates}
    <Card title="Dispatch updates" count={rows?.length ?? null}>
        {#if error}
            <div class="flex items-center gap-2">
                <p class="flex-1 text-sm text-muted">{error}</p>
                <Button size="sm" variant="subtle" onclick={() => retry++}>Retry</Button>
            </div>
        {:else if !rows}
            <p class="text-sm text-dim">Loading updates…</p>
        {:else if !rows.length}
            <p class="text-sm text-dim">No updates on this call.</p>
        {:else}
            {#if total > rows.length}<p class="text-sm text-dim">Latest {rows.length} of {total} updates</p>{/if}
            <ol class="scroll max-h-64 space-y-3">
                {#each rows as row}
                    <li class="text-sm">
                        <div class="flex flex-wrap justify-between gap-x-2 text-[13px] text-muted">
                            <span class="break-words font-semibold">{row.by || 'Dispatch'}</span>
                            <span>{dateTime(row.at)}</span>
                        </div>
                        <p class="whitespace-pre-wrap break-words">{row.text}</p>
                    </li>
                {/each}
            </ol>
        {/if}
    </Card>
{/if}
