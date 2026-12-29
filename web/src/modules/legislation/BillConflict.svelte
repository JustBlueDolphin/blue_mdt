<script>
    import { Button } from '$kit'
    import Modal from '$lib/components/Modal.svelte'
    import { session } from '$lib/session.svelte.js'
    import { BILL_STATUS, voterRoles } from './util.js'
    import { describeField, differences, formOf, resolveDraft } from './draft.js'

    let { base, mine, newer, onclose, onapply } = $props()
    let choices = $state({})
    const roles = $derived(voterRoles(session.departments))
    const latest = $derived(formOf(newer))
    const rows = $derived(differences(base, mine, latest))
    const merged = $derived(resolveDraft(base, mine, latest, choices))
</script>

<Modal title="Review bill changes" width={760} {onclose} draftKey={false}>
    {#if newer.can.edit}
        <p class="text-sm text-muted">Your edits are still here. Independent changes are combined. Choose which version to keep where you both edited the same field, then review the draft before saving.</p>
    {:else}
        <p class="text-sm text-muted">Current stage is {BILL_STATUS[newer.status]?.label ?? newer.status}. You can copy your changes here before loading the saved bill.</p>
    {/if}
    {#each rows as { key, label, source } (key)}
        <section class="part flex flex-col gap-2 text-sm">
            <h3 class="font-semibold">{label}</h3>
            <div class="grid grid-cols-2 gap-3">
                {#each ['mine', 'latest'] as side}
                    <div class="min-w-0">
                        <p class="mb-1 font-semibold text-muted">{side === 'mine' ? 'Your copy' : 'Latest saved'}</p>
                        <p class="select-text whitespace-pre-wrap wrap-anywhere">{describeField(key, side === 'mine' ? mine[key] : latest[key], roles)}</p>
                    </div>
                {/each}
            </div>
            {#if newer.can.edit && !source}
                <div class="flex gap-2">
                    <Button size="sm" variant={choices[key] === 'mine' ? 'filled' : 'subtle'} onclick={() => choices[key] = 'mine'}>Keep mine</Button>
                    <Button size="sm" variant={choices[key] === 'latest' ? 'filled' : 'subtle'} onclick={() => choices[key] = 'latest'}>Use latest</Button>
                </div>
            {:else if newer.can.edit}
                <p class="text-muted">{source === 'mine' ? 'Keeping your edit' : 'Using the saved change'}</p>
            {/if}
        </section>
    {:else}
        <p class="text-sm">The title, charges and voting rules match. Check the latest bill text and stage before continuing.</p>
    {/each}
    {#snippet footer()}
        <Button variant="subtle" onclick={onclose}>Decide later</Button>
        {#if newer.can.edit}
            <Button disabled={!merged} onclick={() => onapply(merged)}>Review merged draft</Button>
        {:else}
            <Button onclick={() => onapply(latest)}>Load saved bill</Button>
        {/if}
    {/snippet}
</Modal>
