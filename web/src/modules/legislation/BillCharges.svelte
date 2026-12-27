<script>
    // The charges of a bill: edited in a draft, compared with the law in force for an amendment.
    import { tick } from 'svelte'
    import { Button } from '$kit'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import ChargeSummary from './ChargeSummary.svelte'
    import { CLASSES } from './util.js'

    let { bill, form = $bindable(), editing = false } = $props()

    // Amendments: compare each charge with the law's live charge of the same code.
    const base = $derived(new Map((bill?.baseCharges ?? []).map((c) => [c.code, c])))
    function change(c) {
        if (bill?.kind !== 'amend' || !bill.baseCharges) return null
        const b = base.get((c.code ?? '').toUpperCase())
        if (!b) return { label: 'New', tone: 'green' }
        const same = b.title === c.title && b.class === c.class && Number(b.fine) === Number(c.fine) && Number(b.jail) === Number(c.jail) && Number(b.points) === Number(c.points) && (b.description ?? '') === (c.description ?? '')
        return same ? null : { label: 'Changed', tone: 'amber' }
    }
    const removed = $derived(bill?.kind === 'amend' && form ? [...base.values()].filter((b) => !form.charges.some((c) => (c.code ?? '').toUpperCase() === b.code)) : [])

    let chargeRows = $state([])
    async function addCharge() {
        form.charges.push({ code: '', title: '', class: 'misdemeanor', fine: 0, jail: 0, points: 0, description: '' })
        await tick()
        const lastCharge = chargeRows[form.charges.length - 1]
        lastCharge?.querySelector('input')?.focus({ preventScroll: true })
        lastCharge?.scrollIntoView({ block: 'nearest' })
    }

    const repeal = $derived(bill.kind === 'repeal')
    const count = $derived(repeal ? (bill.baseCharges ?? []).length : form.charges.length)
</script>

<Card title={repeal ? 'Charges repealed' : 'Charges'} {count} open={editing || count > 0 || removed.length > 0}>
    {#snippet actions()}
        {#if editing && !repeal}
            <Button size="sm" variant="subtle" onclick={addCharge}><Icon name="plus" size={14} /> Add charge</Button>
        {/if}
    {/snippet}

    {#if repeal}
        {#each bill.baseCharges ?? [] as c (c.id)}
            <div class="row">
                <span class="min-w-0 flex-1 text-sm text-muted line-through wrap-anywhere"><span class="mr-2 font-semibold">{c.code}</span>{c.title}</span>
            </div>
        {:else}
            <p class="text-sm text-dim">The law has no charges in force.</p>
        {/each}
    {:else if editing}
        {#each form.charges as c, i (c)}
            <div bind:this={chargeRows[i]} class="part flex flex-col gap-2" data-draft-scope={`charge-${i}`}>
                <div class="flex items-end gap-2">
                    <TextField label="Code" class="min-w-0 flex-1" bind:value={c.code} maxlength={24} />
                    <Select label="Class" class="min-w-0 flex-[1.5]" bind:value={c.class} options={CLASSES} />
                    <button class="top-button hover:text-danger" aria-label={`Remove charge ${c.code || i + 1}`} onclick={() => form.charges.splice(i, 1)}>
                        <Icon name="trash" size={16} />
                    </button>
                </div>
                <TextField label="Offence" bind:value={c.title} maxlength={160} />
                <div class="grid grid-cols-3! gap-2">
                    <TextField label="Fine $" type="number" bind:value={c.fine} />
                    <TextField label="Jail (months)" type="number" bind:value={c.jail} />
                    <TextField label="Points" type="number" bind:value={c.points} />
                </div>
                <TextField label="Description" bind:value={c.description} maxlength={1000} />
                <Badge status={change(c)} />
            </div>
        {:else}
            <p class="text-sm text-dim">No charges. Add a charge if the bill creates an offence.</p>
        {/each}
    {:else}
        {#each form.charges as c (c.code)}
            <div class="row">
                <ChargeSummary charge={c} change={change(c)} />
            </div>
        {:else}
            <p class="text-sm text-dim">This bill includes no charges.</p>
        {/each}
    {/if}

    {#each removed as c (c.code)}
        <div class="row">
            <span class="min-w-0 flex-1 text-sm text-muted line-through wrap-anywhere"><span class="mr-2 font-semibold">{c.code}</span>{c.title}</span>
            <Badge status={{ label: 'Repealed by this bill', tone: 'red' }} />
        </div>
    {/each}
</Card>
