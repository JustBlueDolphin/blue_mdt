<script>
    // A long list that draws only the rows in view. It takes the height its box has left.
    let { items = [], rowHeight = 62, children } = $props()
    let top = $state(0)
    let height = $state(400)
    const first = $derived(Math.max(0, Math.floor(top / rowHeight) - 4))
    const end = $derived(Math.min(items.length, first + Math.ceil(height / rowHeight) + 8))
</script>

<div class="list" bind:clientHeight={height} onscroll={e => top = e.currentTarget.scrollTop}>
    <div style="height: {items.length * rowHeight}px; position: relative">
        <div style="position: absolute; inset: {first * rowHeight}px 0 auto 0">
            {#each items.slice(first, end) as item (item.citizenid)}
                <div style="height: {rowHeight}px">{@render children(item)}</div>
            {/each}
        </div>
    </div>
</div>

<style>
    .list {
        min-height: 0;
        flex: 1 1 0;
        overflow-y: auto;
        scrollbar-gutter: stable;
        margin-right: -10px;
    }

    :global(.narrow) .list {
        height: 440px;
        flex: none;
    }
</style>
