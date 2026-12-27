<script>
    // One hearing on the public docket: where public hearing chips and docket rows open. The server returns only
    // public hearings, and the court document only when it is public too.
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { open, setTitle } from '$lib/router.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { HEARING_STATUS, hearingKind } from './util.js'

    let { params = {}, tab } = $props()

    let hearing = $state(null)
    let error = $state(null)

    $effect(() => {
        params.id
        call('courts.publicHearing', { id: params.id })
            .then((h) => {
                hearing = h
                error = null
                setTitle(tab.key, h.title, h.id)
            })
            .catch((err) => (error = errorText(err)))
    })
</script>

<div class="page scroll">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
    {:else if !hearing}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1">
            <h1 class="break-words">{hearing.title}</h1>
            <div class="facts">
                <span>{hearingKind(hearing.kind)}</span><span>{hearing.id}</span>{#if hearing.caseNo}<span>{hearing.caseNo}</span>{/if}
                <Badge status={HEARING_STATUS[hearing.status]} />
                <span>{dateTime(hearing.startsAt)}</span><span>{hearing.duration} min</span>
            </div>
            </div>
        </header>

        <Card title="Hearing details">
            <dl class="values">
                <div><dt>Courtroom</dt><dd>{hearing.courtroom || 'Not set'}</dd></div>
                <div><dt>Judge</dt><dd>{hearing.judge ?? 'Not set'}</dd></div>
            </dl>
            {#if hearing.docId}
                <div><Button onclick={() => open('court-doc', { id: hearing.docId })}>Open court record</Button></div>
            {/if}
        </Card>
    {/if}
</div>
