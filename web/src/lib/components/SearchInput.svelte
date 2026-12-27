<script>
    import Icon from './Icon.svelte'

    // onsearch fires after typing stops for `delay` ms, and at once on Enter.
    let { value = $bindable(''), placeholder = 'Search', delay = 300, onsearch, autofocus = false, class: className = '' } = $props()

    let timer
    let input = $state()

    function changed() {
        clearTimeout(timer)
        timer = setTimeout(() => onsearch?.(value), delay)
    }

    $effect(() => {
        if (autofocus) input?.focus()
    })
</script>

<div class="search {className}">
    <Icon name="search" size={16} class="flex-none text-dim" />
    <input
        bind:this={input}
        bind:value
        {placeholder}
        aria-label={placeholder}
        oninput={changed}
        onkeydown={(e) => {
            if (e.key === 'Enter') {
                clearTimeout(timer)
                onsearch?.(value)
            }
        }}
    />
    {#if value}
        <button
            aria-label="Clear"
            class="text-dim hover:text-text"
            onclick={() => {
                value = ''
                onsearch?.('')
            }}><Icon name="x" size={14} /></button
        >
    {/if}
</div>

<style>
    .search {
        display: flex;
        align-items: center;
        gap: 9px;
        height: 36px;
        padding: 0 11px;
        border-radius: var(--radius-sm);
        background: var(--card);
        font-size: 14px;
        transition: box-shadow 140ms var(--ease);
    }

    /* In a box or a dialog it is dark, as every field. */
    :global(.card:not(.head)) .search {
        background: var(--well);
    }

    :global(.card:not(.head)) .search:not(:focus-within) {
        box-shadow: inset 0 0 0 1px var(--line);
    }

    .search:focus-within {
        box-shadow: inset 0 0 0 1px var(--accent-light), 0 0 0 3px var(--accent-25);
    }

    /* The box around it is the field. */
    .search input {
        flex: 1;
        min-width: 0;
        height: 100%;
        background: none;
        box-shadow: none !important;
    }
</style>
