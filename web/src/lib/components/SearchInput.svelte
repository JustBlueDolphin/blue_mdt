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
        <button type="button"
            aria-label="Clear search"
            class="text-dim hover:text-text"
            onclick={() => {
                clearTimeout(timer)
                value = ''
                input?.focus()
                onsearch?.('')
            }}><Icon name="x" size={14} /></button
        >
    {/if}
</div>

<style>
    .search {
        display: flex;
        align-items: center;
        gap: 8px;
        min-width: 0;
        max-width: 100%;
        height: var(--toolbar-height);
        padding: 0 11px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: var(--field-rest);
        font-size: 14px;
        transition: box-shadow 140ms var(--ease);
    }

    .search button {
        display: grid;
        place-items: center;
        width: 28px;
        height: 28px;
        margin-right: -6px;
        border-radius: var(--radius-sm);
    }

    .search:hover { box-shadow: inset 0 0 0 1px var(--border-strong); }
    .search:focus-within { box-shadow: var(--field-focus); }

    /* The box around it is the field. */
    .search input {
        flex: 1;
        min-width: 0;
        height: 100%;
        background: none;
        box-shadow: none !important;
    }
</style>
