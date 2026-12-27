<script>
    import Key from './Key.svelte'
    import { cycleKeys } from '../keys.js'

    let { tabs, value = $bindable(), prevKey = 'Q', nextKey = 'E' } = $props()

    let list = $state()

    const onkeydown = (event) => cycleKeys(event, { options: tabs, value, prevKey, nextKey, set: (v) => (value = v) })

    // Keep the active tab visible when the list overflows.
    $effect(() => {
        value
        list?.querySelector('.active')?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
    })
</script>

<svelte:window {onkeydown} />

<nav class="tabs">
    {#if prevKey}<Key>{prevKey}</Key>{/if}
    <div class="list" bind:this={list}>
        {#each tabs as tab (tab.value)}
            <button class:active={tab.value === value} onclick={() => (value = tab.value)}>{tab.label}</button>
        {/each}
    </div>
    {#if nextKey}<Key>{nextKey}</Key>{/if}
</nav>

<style>
    .tabs {
        display: flex;
        align-items: center;
        gap: 8px;
    }

    .list {
        flex: 1;
        min-width: 0;
        display: flex;
        gap: 4px;
        padding: 3px;
        border-radius: var(--radius-sm);
        background: rgba(0, 0, 0, 0.22);
        box-shadow: var(--inset);
        overflow-x: auto;
        scrollbar-width: none;
    }

    .list::-webkit-scrollbar {
        display: none;
    }

    button {
        flex: none;
        height: 28px;
        padding: 0 11px;
        border-radius: 6px;
        font-size: 12.5px;
        font-weight: 600;
        color: var(--text-muted);
        transition: background 140ms var(--ease), color 140ms var(--ease);
    }

    button:hover:not(.active) {
        color: var(--text);
        background: var(--surface);
    }

    button.active {
        background: var(--select-bar);
        color: var(--text);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.14);
    }
</style>
