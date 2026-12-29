<script>
    // Suspects, victims, witnesses and officers of a report. Each change saves the whole list; the server
    // checks every citizenid and drops charges of people who are no longer suspects.
    import { call, errorText } from '$lib/api.js'
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import RefChip from '$lib/components/RefChip.svelte'
    import { can } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import { recordError, ROLES } from './common.js'

    let { id, people, canEdit = false, onsaved, saving = $bindable(false) } = $props()

    let nearby = $state(null), role = $state('suspect')

    async function find(partner = false) {
        saving = true
        try {
            const result = await call('records.nearby', { id })
            if (!partner) { nearby = result.people ?? []; return }
            const officers = result.officers ?? []
            if (officers.length < 2) toast('No visible partner in your vehicle.', 'info')
            if (officers.length) await change('officer', [...byRole.officer, ...officers])
        } catch (err) { toast(recordError(err) ?? errorText(err), 'error') }
        finally { saving = false }
    }

    const byRole = $derived(Object.fromEntries(Object.keys(ROLES).map((role) => [
        role,
        people.filter((p) => p.role === role).map((p) => ({ type: role === 'officer' ? 'officer' : 'person', id: p.citizenid })),
    ])))

    async function change(role, picked) {
        const ids = [...new Set((picked ?? []).map((p) => p.id))]
        const next = people.filter((p) => p.role !== role).concat(ids.map((citizenid) => ({ citizenid, role })))
        saving = true
        try {
            await call('records.reports.people', { id, people: next })
        } catch (err) {
            toast(recordError(err) ?? errorText(err), 'error')
        } finally {
            // Another whole-list save must start from the newly acknowledged set of people.
            await onsaved?.()
            saving = false
        }
    }
</script>

<div class="flex flex-col gap-3" class:opacity-60={saving}>
    {#if !website && canEdit}
        <div class="flex flex-wrap gap-2">
            {#if can('people.view')}<Button size="sm" variant="subtle" disabled={saving} onclick={() => nearby ? nearby = null : find()}>{nearby ? 'Close nearby' : 'People near me'}</Button>{/if}
            {#if can('officers.view')}<Button size="sm" variant="subtle" disabled={saving} onclick={() => find(true)}>Me and my partner</Button>{/if}
        </div>
        {#if nearby}
            <div data-no-draft class="flex flex-col gap-2 bg-surface p-3">
                <select class="h-8 px-2 text-sm" aria-label="Add nearby person as" bind:value={role}>
                    <option value="suspect">Suspect</option><option value="victim">Victim</option><option value="witness">Witness</option>
                </select>
                {#each nearby as person (person.id)}
                    <div class="flex items-center justify-between gap-2">
                        <RefChip type="person" id={person.id} />
                        <Button size="sm" disabled={saving || byRole[role].some((p) => p.id === person.id)} onclick={() => change(role, [...byRole[role], person])}>Add, {person.metres} m away</Button>
                    </div>
                {:else}<p class="text-sm text-muted">Nobody visible within 10 metres.</p>{/each}
            </div>
        {/if}
    {/if}
    {#each Object.entries(ROLES) as [role, label] (role)}
        {#if canEdit || byRole[role].length}
            <RecordPicker {label} types={[role === 'officer' ? 'officer' : 'person']} multiple value={byRole[role]} disabled={!canEdit || saving} placeholder="Add" onchange={(v) => change(role, v)} />
        {/if}
    {/each}
    {#if !canEdit && people.length === 0}<p class="text-sm text-dim">Nobody added.</p>{/if}
</div>
