<script>
    import Key from './Key.svelte'

    // hints: [{ key: 'Enter', label: 'Select', align?: 'right' }]
    let { hints } = $props()

    const left = $derived(hints.filter((h) => h.align !== 'right'))
    const right = $derived(hints.filter((h) => h.align === 'right'))
</script>

{#snippet hint(h)}
    <button class="hint" class:clickable={h.onclick} onclick={h.onclick}>
        <Key>{h.key}</Key>
        <span>{h.label}</span>
    </button>
{/snippet}

<div class="bar">
    <div class="group">
        {#each left as h (h.label)}{@render hint(h)}{/each}
    </div>
    <div class="group">
        {#each right as h (h.label)}{@render hint(h)}{/each}
    </div>
</div>

<style>
    .bar {
        display: flex;
        justify-content: space-between;
        gap: 16px;
    }

    .group {
        display: flex;
        gap: 18px;
    }

    .hint {
        display: flex;
        align-items: center;
        gap: 7px;
        font-size: 12.5px;
        font-weight: 500;
        color: var(--text-muted);
        cursor: default;
        transition: color 140ms var(--ease);
    }

    .hint.clickable {
        cursor: pointer;
    }

    .hint.clickable:hover {
        color: var(--text);
    }
</style>
