<script>
    import { Button } from '$kit'
    import { money, quantity } from '$lib/format.js'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { fields, roles } from './negotiations.js'

    let { charge = $bindable(), row, rules, busy, compact = false, children = null } = $props()
    let editing = $state(false)
    const labels = { jail: 'Jail (months)', fine: 'Fine ($)', parole: 'Parole (months)', points: 'Points', licencePoints: 'Licence points' }
    const options = $derived(Object.entries(roles).map(([value, label]) => ({
        value, label: value === 'principal' ? label : `${label} · ${rules.classes[charge.class]?.[value] ?? 1}×`,
    })))

    function edit(field, input) {
        charge.edits[field] = input.value === '' && !input.validity.badInput ? null : input.valueAsNumber
    }
</script>

<div class="part flex flex-none flex-col gap-2" data-no-draft>
    <div class="flex flex-wrap items-end gap-2">
        <div class="min-w-0 flex-1 self-center">
            <p class="wrap-anywhere text-sm font-semibold">{charge.title}{!compact && charge.count > 1 ? ` ×${charge.count}` : ''}</p>
            <p class="sub">
                <span>{charge.code}</span>
                <span>{money(row.line.fine)}</span>
                <span>{quantity(row.line.jail, 'month')}</span>
            </p>
        </div>
        {@render children?.()}
        {#if rules.canNegotiate || rules.canAdjust}
            <div class="flex items-end gap-2" class:w-full={compact}>
                {#if rules.canNegotiate}
                    <Select class={compact ? 'flex-1' : 'w-48'} label={`Role on ${charge.code}`} {options} bind:value={charge.role} disabled={busy} />
                {/if}
                {#if rules.canAdjust}
                    <Button variant="subtle" disabled={busy} onclick={() => (editing = !editing)}>{editing ? 'Done' : row.line.edited ? 'Adjusted' : 'Edit terms'}</Button>
                {/if}
            </div>
        {/if}
    </div>
    {#if editing}
        <div class="flex flex-col gap-2 rounded-md bg-surface p-3">
            <p class="text-[13px] text-muted">Enter whole amounts for {charge.count === 1 ? 'this charge' : `all ${charge.count} counts`} before a plea. Leave a field blank to keep the suggested value.</p>
            <div class="grid gap-2 {compact ? 'grid-cols-2' : 'grid-cols-3'}">
                {#each fields as key (key)}
                    {@const maximum = row.limits[key].toLocaleString('en-US')}
                    <TextField type="number" label={labels[key]} value={charge.edits[key] ?? ''} placeholder={String(row.automatic[key])}
                        disabled={busy} oninput={(event) => edit(key, event.currentTarget)}
                        error={row.invalid[key] ? `Use 0 to ${maximum}.` : null} />
                {/each}
                <div class="self-end">
                    <Button size="sm" variant="subtle" disabled={busy || !Object.values(charge.edits).some(v => v != null)} onclick={() => (charge.edits = {})}>Reset amounts</Button>
                </div>
            </div>
        </div>
    {:else if row.line.edited || row.line.parole || row.line.points || row.line.licencePoints}
        <p class="sub">
            <span>{quantity(row.line.parole, 'month')} parole</span><span>{quantity(row.line.points, 'point')}</span><span>{quantity(row.line.licencePoints, 'licence point')}</span>
            {#if Object.keys(row.invalid).length}<span class="text-danger">Check amounts</span>{/if}
        </p>
    {/if}
</div>
