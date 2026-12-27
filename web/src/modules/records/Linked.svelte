<script>
    // Linked records (evidence on a report, reports in a case...): rows open the record, a picker links more.
    // Only what the viewer may see is listed; the server filters it.
    import Icon from '$lib/components/Icon.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import { openRecord } from '$lib/refs.js'
    import Badge from '$lib/components/Badge.svelte'

    let { type, items = [], statuses = {}, canAdd = false, canRemove = false, onadd = null, onremove = null, empty = 'Nothing linked.' } = $props()

    let picked = $state(null)

    function add(value) {
        if (!value) return
        onadd?.(value)
        picked = null
    }
</script>

<div class="flex flex-col gap-1.5">
    {#each items as item (item.id)}
        <div class="row">
            <button class="flex min-w-0 flex-1 items-center gap-2 text-left" onclick={() => openRecord(type, item.id)}>
                <span class="text-[13px] font-semibold text-dim">#{item.number}</span>
                <span class="min-w-0 flex-1 truncate text-sm font-semibold">{item.title}</span>
                <Badge status={statuses[item.status]} />
            </button>
            {#if canRemove}
                <button class="text-dim hover:text-danger" aria-label="Unlink" onclick={() => onremove?.(item)}><Icon name="x" size={13} /></button>
            {/if}
        </div>
    {:else}
        <p class="text-sm text-dim">{empty}</p>
    {/each}
    {#if canAdd}
        <RecordPicker types={[type]} bind:value={picked} placeholder="Link existing…" onchange={add} />
    {/if}
</div>
