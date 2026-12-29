<script>
    // Picks people or records through refs.search, so it only offers what the viewer may see.
    //   <RecordPicker types={['person']} bind:value label="Suspect" />            value: { type, id, title } | null
    //   <RecordPicker types={['vehicle']} multiple bind:value label="Vehicles" />  value: [{ type, id, title }]
    // `types` limits the record types (leave out for every '@' and '#' type).
    import { session } from '../session.svelte.js'
    import { call } from '../api.js'
    import Icon from './Icon.svelte'
    import RefChip from './RefChip.svelte'

    let { value = $bindable(null), types = null, multiple = false, label = null, placeholder = 'Search', disabled = false, onchange = null } = $props()

    let query = $state('')
    const id = $props.id()
    let results = $state([])
    let index = $state(0)
    let focused = $state(false)
    let timer
    let request = 0

    const picked = $derived(multiple ? (value ?? []) : value ? [value] : [])

    $effect(() => {
        session.generation
        request++
        results = []
        return () => clearTimeout(timer)
    })

    const keyOf = (ref) => ref.type + ':' + ref.id

    function search() {
        results = []
        const generation = session.generation
        clearTimeout(timer)
        const id = ++request
        if (!query.trim()) return void (results = [])
        timer = setTimeout(async () => {
            const found = await call('refs.search', { query: query.trim(), types, limit: 10 }).catch(() => [])
            if (id === request && generation === session.generation) {
                const seen = new Set(picked.map(keyOf))
                results = (found ?? []).filter((item) => {
                    const key = keyOf(item)
                    if (seen.has(key)) return false
                    seen.add(key)
                    return true
                })
                index = 0
            }
        }, 200)
    }

    function pick(item) {
        request++
        const entry = { type: item.type, id: item.id, title: item.title }
        value = multiple ? [...picked, entry] : entry
        query = ''
        results = []
        onchange?.(value)
    }

    function remove(item) {
        value = multiple ? picked.filter((p) => p !== item) : null
        onchange?.(value)
    }

    function onkeydown(event) {
        if (!results.length) return
        if (event.key === 'ArrowDown') index = (index + 1) % results.length
        else if (event.key === 'ArrowUp') index = (index - 1 + results.length) % results.length
        else if (event.key === 'Enter') pick(results[index])
        else if (event.key === 'Escape') results = []
        else return
        event.preventDefault()
    }
</script>

<div class="flex min-w-0 flex-col gap-1.5">
    {#if label}
        {#if !disabled && (multiple || picked.length === 0)}
            <label class="label" for={id}>{label}</label>
        {:else}
            <span class="label">{label}</span>
        {/if}
    {/if}
    <div data-no-draft class="pick relative flex min-h-9 flex-wrap items-center gap-1.5 px-2 py-1.5" class:still={disabled}>
        {#each picked as item (keyOf(item))}
            <span class="inline-flex items-center gap-0.5">
                <RefChip type={item.type} id={item.id} title={item.title} />
                {#if !disabled}
                    <button type="button" class="text-dim hover:text-text" aria-label="Remove" onclick={() => remove(item)}><Icon name="x" size={12} /></button>
                {/if}
            </span>
        {/each}
        {#if !disabled && (multiple || picked.length === 0)}
            <input
                {id}
                aria-label={label || placeholder}
                class="h-6 min-w-24 flex-1 px-1 text-sm"
                {placeholder}
                bind:value={query}
                oninput={search}
                {onkeydown}
                onfocus={() => (focused = true)}
                onblur={() => setTimeout(() => (focused = false), 150)}
            />
        {/if}
        {#if focused && results.length}
            <div class="absolute top-full left-0 z-30 mt-1 flex max-h-72 w-full min-w-64 flex-col overflow-y-auto bg-window p-1" role="listbox">
                {#each results as item, i (keyOf(item))}
                    <button type="button" class="flex flex-col px-3 py-1.5 text-left" class:sel={i === index} onmousedown={event => event.preventDefault()} onclick={() => pick(item)}>
                        <span class="text-sm font-semibold">{item.title}</span>
                        {#if item.subtitle}<span class="text-xs opacity-70">{item.subtitle}</span>{/if}
                    </button>
                {/each}
            </div>
        {/if}
    </div>
</div>

<style>
    .pick {
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }

    .pick:focus-within {
        box-shadow: inset 0 0 0 1px var(--accent-light), 0 0 0 3px var(--accent-25);
    }

    .pick.still {
        min-height: 0;
        padding: 0;
        background: none;
        box-shadow: none;
    }

    /* The box around it is the field. */
    .pick input {
        background: none;
        box-shadow: none !important;
    }
</style>
