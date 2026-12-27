<script>
    // Tag chips for a list of tag ids (list rows). Tags load once per MDT opening.
    import { loadTags, tagById } from '$lib/tags.svelte.js'
    import TagChip from '$lib/components/TagChip.svelte'

    let { ids = [] } = $props()

    $effect(() => {
        if (ids.length) loadTags()
    })
</script>

{#each ids as id (id)}
    {@const tag = tagById(id)}
    {#if tag}<TagChip {tag} small />{/if}
{/each}
