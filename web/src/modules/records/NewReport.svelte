<script>
    import { onMount } from 'svelte'
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, errorText } from '$lib/api.js'
    import { close, open } from '$lib/router.svelte.js'
    import NewRecord from './NewRecord.svelte'
    import { recordError } from './common.js'

    let { params = {}, tab } = $props()
    let error = $state('')
    async function start() {
        error = ''
        try {
            const { id } = await call('records.reports.create', { call: params.call })
            if (open('report', { id })) await close(tab.key)
            else error = 'Close a tab to open this report.'
        } catch (err) { error = recordError(err) ?? errorText(err) }
    }

    onMount(() => { if (!website && params.call != null) start() })
</script>

{#if params.call == null}
    <NewRecord type="report" onclose={() => close(tab.key)} />
{:else if website}
    <div class="page">
        <p class="text-sm text-muted">Open the MDT in game to start a report from a dispatch call.</p>
    </div>
{:else}
    <div class="page">
        <header class="card head">
            <h1 class="flex-1">Dispatch call #{params.call}</h1>
            {#if error}<Button onclick={start}>Try again</Button>{/if}
        </header>
        {#if error}<p role="alert" class="text-sm text-danger">{error}</p>
        {:else}<p role="status" class="text-sm text-dim">Opening report…</p>{/if}
    </div>
{/if}
