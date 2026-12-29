<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import Card from '$lib/components/Card.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { money, whole } from './common.js'
    import { actions } from './actions.svelte.js'

    let { home, refresh } = $props()
    const action = actions(() => refresh())
    let previous = $state(untrack(() => ({ ...home.settings })))
    let form = $state(untrack(() => ({ ...previous })))
    const fields = [
        ['grantWeekly', 'State grant per week ($)', 0, 2147483647],
        ['maxRate', 'Highest tax rate (%)', 0, 100],
        ['judgeLimit', 'Judge required above ($ per department in 24 hours)', 0, 2147483647],
        ['autoHours', 'Automatic approval after (hours)', 1, 8760],
    ]
    const stale = $derived(Object.keys(previous).some((key) => previous[key] !== home.settings[key]))
    const valid = $derived(fields.every(([key, , min, max]) => whole(form[key], min, max)))
    function reset() {
        previous = { ...home.settings }
        form = { ...previous }
    }
    async function save() {
        if (await action.run('saveSettings', { ...form, previous }, 'State settings saved.', {
            title: 'Save state settings?', confirm: 'Save settings', danger: !form.enabled,
            body: (form.enabled ? 'Budget on' : 'Budget off') + '. State grant of ' + money(form.grantWeekly) + ' a week. Taxes up to ' + form.maxRate + '%. A judge signs above ' + money(form.judgeLimit) + ' per department in 24 hours. Automatic approval after ' + form.autoHours + ' hours.',
        })) previous = { ...form }
    }
</script>

{#if stale}
    <p class="notice" style="--tone: var(--tone-red)" role="alert">Another administrator changed these settings. Reload to see the new values.</p>
{/if}
<div class="cols">
    <div>
        <Card title="City budget">
            {#snippet actions()}
                <label class="label flex items-center gap-2">
                    {form.enabled ? 'On' : 'Off'}
                    <Toggle label="City budget" checked={form.enabled} onchange={(value) => form.enabled = value} />
                </label>
            {/snippet}
            <p class="text-sm text-muted">When the budget is off, taxes and daily payments stop. The state pays wages.</p>
        </Card>
    </div>
    <div class="wide">
        <Card title="Funding and approvals">
            {#snippet actions()}
                <Button size="sm" variant="subtle" onclick={reset}>Reload</Button>
                <Button size="sm" disabled={stale || !valid || action.busy} onclick={save}>Save settings</Button>
            {/snippet}
            <div class="grid grid-cols-2 items-end gap-3 in-[.narrow]:grid-cols-1">
                {#each fields as [key, label, min, max] (key)}
                    <TextField {label} type="number" bind:value={form[key]} error={whole(form[key], min, max) ? null : 'Use a whole number from ' + min.toLocaleString('en-US') + ' to ' + max.toLocaleString('en-US') + '.'} />
                {/each}
            </div>
        </Card>
    </div>
</div>
