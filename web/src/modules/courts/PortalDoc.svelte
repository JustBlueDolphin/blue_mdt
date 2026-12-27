<script>
    // One public court record in the civilian portal. The server strips private links and chips.
    import { call, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { open, setTitle } from '$lib/router.svelte.js'
    import Attachments from './Attachments.svelte'
    import DocView from '$lib/components/DocView.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import Card from '$lib/components/Card.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import { DOC_STATUS, HEARING_STATUS, hearingKind, kindLabel, roleLabel } from './util.js'

    let { params = {}, tab } = $props()

    let doc = $state(null)
    let error = $state(null)

    $effect(() => {
        params.id
        call('courts.publicDoc', { id: params.id })
            .then((d) => {
                doc = d
                error = null
                setTitle(tab.key, d.title, d.id)
            })
            .catch((err) => (error = errorText(err)))
    })
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
    {:else if !doc}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1">
            <h1 class="break-words">{doc.title}</h1>
            <div class="facts">
                <span>{kindLabel(doc.kind)}</span><span>{doc.id}</span>{#if doc.caseNo}<span>{doc.caseNo}</span>{/if}
                <Badge status={DOC_STATUS[doc.status]} />
                <span>Filed {dateTime(doc.createdAt)}</span>
            </div>
            </div>
        </header>

        <div class="cols">
            <div class="wide">
                <Card title="Document" class="fill"><DocView doc="courts.body" id={doc.id} /></Card>
                {#if doc.attachments.length}
                    <Card title="Attachments" count={doc.attachments.length}><Attachments attachments={doc.attachments} /></Card>
                {/if}
            </div>
            <div>
                <Card title="Parties">
                    {#each doc.parties as p, i (i)}
                        <div class="row justify-between text-sm"><span>{p.name}</span><span class="label">{roleLabel(p.role)}</span></div>
                    {:else}
                        <p class="text-sm text-dim">None listed.</p>
                    {/each}
                </Card>
                {#if doc.hearings.length}
                    <Card title="Hearings">
                        {#each doc.hearings as h (h.id)}
                            <button class="row justify-between text-sm" onclick={() => open('hearing', { id: h.id })}>
                                <span class="min-w-0 flex-1"><span class="font-semibold">{hearingKind(h.kind)}</span><span class="sub"><span>{dateTime(h.startsAt)}</span>{#if h.courtroom}<span>{h.courtroom}</span>{/if}</span></span>
                                <Badge status={HEARING_STATUS[h.status]} />
                            </button>
                        {/each}
                    </Card>
                {/if}
                {#if doc.links.length}
                    <Card title="Related public records">
                        <div class="flex flex-wrap gap-1">{#each doc.links as l (l.type + l.id)}<RefChip type={l.type} id={l.id} />{/each}</div>
                    </Card>
                {/if}
            </div>
        </div>
    {/if}
</div>
