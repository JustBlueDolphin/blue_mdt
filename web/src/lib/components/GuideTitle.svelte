<script>
    import { matchService } from '../services.js'
    import Field from './Field.svelte'

    let { department, taken, onchoose } = $props()
    const service = $derived(matchService(department))
    const used = $derived(new Set(taken.filter(Boolean).map(name => name.trim().toLowerCase())))
    function copy(event) {
        const control = event.currentTarget
        if (control.value) onchoose(control.value)
        control.value = ''
    }
</script>

{#if service}
    <Field label="Copy a guide title" hint="Only the title is copied. A callsign prefix is independent of seniority.">
        <select aria-label="Copy a guide title" class="h-9 min-w-0 px-2.5 text-sm" data-no-draft onchange={copy}>
            <option value="">Choose from {service.short}…</option>
            {#each service.ranks as [title, prefix] (title)}
                {@const unavailable = used.has(title.toLowerCase())}
                <option value={title} disabled={unavailable}>{title}{prefix ? ' · Prefix ' + prefix : ''}{unavailable ? ' · In use' : ''}</option>
            {/each}
        </select>
    </Field>
{/if}
