<script>
    // Picks tag ids. Only tags the viewer may apply are offered; tags already on a record that the viewer may
    // not use stay and cannot be removed (the server keeps them either way).
    import { loadTags, tagById, tags } from '../tags.svelte.js'
    import Field from './Field.svelte'
    import Icon from './Icon.svelte'
    import TagChip from './TagChip.svelte'

    let { value = $bindable([]), label = 'Tags', disabled = false, onchange = null } = $props()

    let open = $state(false)
    let query = $state('')

    $effect(() => {
        loadTags()
    })

    const usable = $derived(new Set(tags.usable.map((t) => t.id)))
    const options = $derived(tags.usable.filter((t) => !value.includes(t.id) && t.name.toLowerCase().includes(query.toLowerCase())))

    function set(next) {
        value = next
        onchange?.(next)
    }
</script>

<Field {label}>
    <div class="relative flex min-h-7 flex-wrap items-center gap-1.5">
        {#each value as id (id)}
            <TagChip tag={tagById(id)} onremove={!disabled && usable.has(id) ? () => set(value.filter((v) => v !== id)) : null} />
        {/each}
        {#if !disabled}
            <button class="inline-flex h-7 items-center gap-1 rounded-md bg-surface px-2.5 text-[13px] font-semibold text-muted hover:bg-surface-hover hover:text-text" onclick={() => (open = !open)}>
                <Icon name="plus" size={13} /> Add tag
            </button>
        {/if}
        {#if open}
            <div class="absolute top-full left-0 z-30 mt-1 flex max-h-72 w-72 flex-col gap-1 bg-window p-2" role="listbox">
                <!-- svelte-ignore a11y_autofocus -->
                <input class="h-9 shrink-0 px-3 text-sm" placeholder="Find a tag" bind:value={query} autofocus />
                <div class="overflow-y-auto">
                    {#each options as tag (tag.id)}
                        <button
                            class="flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left hover:bg-surface-hover"
                            onclick={() => {
                                set([...value, tag.id])
                                open = false
                                query = ''
                            }}
                        >
                            <TagChip {tag} />
                            {#if tag.description}<span class="truncate text-xs text-dim">{tag.description}</span>{/if}
                        </button>
                    {:else}
                        <p class="p-2 text-xs text-dim">No tags to add.</p>
                    {/each}
                </div>
            </div>
        {/if}
    </div>
</Field>
