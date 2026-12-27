<script>
    import { audiences, array } from './common.js'

    let { name, label, hint, value = $bindable(), choices, department, editable = true, error, clear, check } = $props()
    let query = $state('')
    const uid = $props.id()
    const selectable = $derived(value.mode === 'jobs' || value.mode === 'roles')
    const items = $derived(array(choices[value.mode]).filter(item => name === 'audience' || item.department === department))
    const results = $derived(items.filter(item => item.label.toLowerCase().includes(query.trim().toLowerCase())))
    const missing = $derived(value.ids.filter(id => !items.some(item => item.id === id)))
    function choose(id, selected) {
        value.ids = selected ? [...value.ids, id] : value.ids.filter(other => other !== id)
        clear()
    }
</script>

<fieldset class="min-w-0 rounded-box-sm bg-well px-4 py-3" disabled={!editable}
    onfocusin={clear} onfocusout={e => { if (!e.currentTarget.contains(e.relatedTarget)) check() }}>
    <legend class="sr-only">{label}</legend>
    <label class="flex flex-wrap items-center justify-between gap-2">
        <span class="text-sm font-semibold">{label}</span>
        <select class="h-9 max-w-full min-w-48 px-3 text-sm" data-field={name} value={value.mode}
            aria-invalid={!!error} aria-describedby={uid + '-hint'}
            onchange={event => { value = { mode: event.currentTarget.value, ids: [] }; query = ''; clear() }}>
            {#each audiences[name] as option}
                <option value={option.value}>{option.label}</option>
            {/each}
        </select>
    </label>
    <p class="mt-2 text-[13px]" class:text-danger={!!error} class:text-muted={!error} id={uid + '-hint'}>{error || hint}</p>
    {#if selectable}
        <div class="mt-3 flex flex-wrap items-center gap-2">
            {#if items.length > 8}
                <input class="h-9 min-w-0 flex-1 px-3 text-sm" bind:value={query} placeholder="Filter options" aria-label={'Filter ' + label.toLowerCase()} />
            {/if}
            <span class="text-xs text-muted">{value.ids.length} selected</span>
        </div>
        <div class="mt-2 grid max-h-44 grid-cols-[repeat(auto-fit,minmax(min(200px,100%),1fr))] gap-x-3 gap-y-2 overflow-auto">
            {#each missing as id}
                <label class="flex items-center gap-2 text-sm text-danger">
                    <input type="checkbox" checked onchange={() => choose(id, false)} />Unavailable · uncheck to remove
                </label>
            {/each}
            {#each results as item (item.id)}
                <label class="flex cursor-pointer items-center gap-2 text-sm wrap-anywhere">
                    <input type="checkbox" checked={value.ids.includes(item.id)} onchange={e => choose(item.id, e.currentTarget.checked)} />
                    {item.label}
                </label>
            {:else}
                <p class="text-sm text-muted">No matching options.</p>
            {/each}
        </div>
    {/if}
</fieldset>
