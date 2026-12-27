<script>
    import { onMount } from 'svelte'
    import { Button } from '$kit'
    import { can, session } from '$lib/session.svelte.js'
    import { call, errorText } from './api.js'
    import { chargeClasses, messages, validFactor, validateRules } from './negotiations.js'
    import Card from '$lib/components/Card.svelte'
    import Field from '$lib/components/Field.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import TextField from '$lib/components/TextField.svelte'

    let rules = $state(null)
    let initial = $state('')
    let loading = $state(true)
    let busy = $state(false)
    let error = $state(null)
    let stale = $state(false)
    let saved = $state(false)
    const dirty = $derived(!!rules && initial !== JSON.stringify(rules))
    const invalid = $derived(rules && validateRules(rules))
    const editable = $derived(rules && can(rules.version ? 'people_settings.edit' : 'people_settings.create'))
    const blocked = $derived(!editable || busy || loading || stale)

    function accept(next) {
        // FiveM can encode an empty Lua array as an empty object.
        rules = { ...next, deals: Array.isArray(next.deals) ? next.deals : [] }
        initial = JSON.stringify(rules)
        error = null
        stale = false
    }
    async function load() {
        const generation = session.generation
        loading = true
        saved = false
        try {
            const result = await call('people.negotiationSettings')
            if (generation === session.generation) accept(result)
            else error = errorText('session_changed')
        } catch (err) {
            error = messages[err.code] ?? errorText(err)
        } finally {
            loading = false
        }
    }
    onMount(() => { load() })

    function add() {
        const example = !rules.deals.length
        rules.deals.push({ id: crypto.randomUUID(), name: example ? 'Guilty plea' : '', enabled: true,
            time: example ? 0.8 : 1, fine: example ? 0.5 : 1 })
    }

    async function save() {
        if (blocked || invalid || !dirty) return
        const generation = session.generation
        busy = true
        saved = false
        try {
            const next = await call('people.saveNegotiations', $state.snapshot(rules))
            if (generation !== session.generation) {
                stale = true
                error = 'Your session changed. Reload to check which terms were saved.'
                return
            }
            accept(next)
            saved = true
        } catch (err) {
            stale = err.code === 'stale'
            error = stale ? 'Someone changed the plea settings. Reload to review their changes before editing again.' : errorText(err)
        } finally {
            busy = false
        }
    }
</script>

{#snippet factor(target, key, label)}
    <Field {label} error={validFactor(target[key]) ? null : 'Use 0 to 1.'}>
        <input class="h-9 min-w-0 px-3 text-sm" type="number" min="0" max="1" step="0.01" bind:value={target[key]} disabled={blocked} />
    </Field>
{/snippet}

<Card title="Plea deals">
    {#snippet actions()}
        {#if rules && editable}
            {#if saved && !dirty}<span role="status" class="text-sm text-success">Plea settings saved.</span>{/if}
            <Button size="sm" disabled={blocked || !!invalid || !dirty} onclick={save}>{busy ? 'Saving…' : 'Save plea settings'}</Button>
        {/if}
    {/snippet}
    {#if error}
        <p role="alert" class="text-sm text-danger">{error}</p>
        {#if stale || !rules}<div><Button size="sm" variant="subtle" disabled={loading} onclick={load}>{stale ? 'Discard edits and reload' : 'Try again'}</Button></div>{/if}
    {/if}
    {#if loading}
        <p class="text-sm text-dim">Loading plea settings…</p>
    {:else if rules}
        <div class="flex flex-col gap-3" data-no-draft>
            <p class="text-[13px] text-dim">Police and DOJ share these terms for new sentences. Use multipliers from 0 to 1 with up to two decimal places. For example, 0.8× keeps 80% of the jail time.</p>
            {#if !editable}<p class="text-sm text-muted">You can view these terms. Saving requires the People settings {rules.version ? 'edit' : 'create'} permission.</p>{/if}
            {#each rules.deals as deal (deal.id)}
                <div class="part flex flex-wrap items-start gap-2">
                    <TextField class="min-w-36! flex-1" label="Deal name" maxlength={60} bind:value={deal.name} disabled={blocked} />
                    <div class="grid w-48 grid-cols-2 gap-2">
                        {@render factor(deal, 'time', 'Jail ×')}
                        {@render factor(deal, 'fine', 'Fine ×')}
                    </div>
                    <div class="flex h-9 items-center gap-2 self-end">
                        <label class="flex items-center gap-2 text-sm"><input type="checkbox" disabled={blocked} bind:checked={deal.enabled} /> Enabled</label>
                        <button type="button" class="step hover:text-danger" disabled={blocked} aria-label={`Remove ${deal.name || 'deal'}`}
                            onclick={() => rules.deals = rules.deals.filter(d => d.id !== deal.id)}><Icon name="x" size={13} /></button>
                    </div>
                </div>
            {:else}
                <p class="text-sm text-muted">No plea deals. The first new deal starts with a guilty plea example.</p>
            {/each}
            {#if editable}
                <div><Button size="sm" variant="subtle" disabled={blocked || rules.deals.length >= 20} onclick={add}><Icon name="plus" size={13} /> Add plea deal</Button></div>
            {/if}

            <div class="border-t border-line pt-3">
                <h3 class="text-sm font-semibold">Charge multipliers</h3>
                <p class="mt-1 text-[13px] text-dim">Principal always uses 1×. Accomplice and accessory scale the fine and jail time for each charge. Parole is a share of the adjusted jail months before the plea or reduction, for RP only.</p>
            </div>
            {#each Object.entries(chargeClasses) as [key, label] (key)}
                {@const row = rules.classes[key]}
                <fieldset class="grid min-w-0 grid-cols-3 gap-2">
                    <legend class="mb-1 text-sm font-semibold">{label}</legend>
                    {@render factor(row, 'accomplice', 'Accomplice ×')}
                    {@render factor(row, 'accessory', 'Accessory ×')}
                    {@render factor(row, 'parole', 'Parole ×')}
                </fieldset>
            {/each}
            {#if invalid}<p role="alert" class="text-sm text-danger">{invalid}</p>{/if}
        </div>
    {/if}
</Card>
