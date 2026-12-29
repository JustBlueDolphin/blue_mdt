<script>
    // Photos of evidence or attachments of a case: thumbnails that open full size, remove, and one ImageField
    // (take a photo or paste a link) that adds the next one. The server checks every URL.
    import { onDestroy } from 'svelte'
    import { session } from '$lib/session.svelte.js'
    import Icon from '$lib/components/Icon.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import Modal from '$lib/components/Modal.svelte'

    let { items = [], purpose, canEdit = false, onadd, onremove, refresh, empty = 'No photos.' } = $props()

    let viewing = $state(null)
    let active = true
    onDestroy(() => { active = false })

    async function added(url, retry) {
        if (!canEdit || !url) return false
        // A timed-out write might have reached the record. Check before appending the same URL.
        const generation = session.generation
        const existing = retry ? await refresh() : items
        if (!active || generation !== session.generation || !canEdit || !existing) return false
        if (existing.some(image => image.url === url)) return true
        return await onadd(url) !== false
    }
</script>

<div class="flex flex-col gap-2">
    {#if items.length}
        <div class="photos">
            {#each items as item (item.id)}
                <div class="group relative aspect-square overflow-hidden rounded-box-sm bg-well">
                    <button class="size-full" onclick={() => (viewing = item)} aria-label="Open photo">
                        <img src={item.url} alt={item.label ?? ''} loading="lazy" class="size-full object-cover" />
                    </button>
                    {#if canEdit}
                        <button class="absolute top-1.5 right-1.5 rounded-md bg-rail p-1 text-muted opacity-0 group-focus-within:opacity-100 group-hover:opacity-100 hover:text-danger" aria-label="Remove photo" onclick={() => onremove(item)}><Icon name="x" size={13} /></button>
                    {/if}
                </div>
            {/each}
        </div>
    {:else}
        <p class="text-sm text-dim">{empty}</p>
    {/if}
    {#if canEdit}
        <ImageField {purpose} label="Add" size={72} onchange={added} />
    {/if}
</div>

{#if viewing}
    <Modal title={viewing.label || 'Photo'} width={900} onclose={() => (viewing = null)}>
        <img src={viewing.url} alt={viewing.label ?? ''} class="min-h-0 w-full rounded-box-sm object-contain" />
    </Modal>
{/if}

<style>
    .photos {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(120px, 1fr));
        gap: 8px;
    }
</style>
