<script>
    import Icon from '$lib/components/Icon.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import Select from '$lib/components/Select.svelte'
    import { ROLES, roleLabel } from './util.js'

    let { parties = $bindable([]), editing = false, max = 20, onchange, actions, hearing = false, judge = null } = $props()
    let role = $state('defendant')
    let pick = $state(null)
    const roles = $derived(hearing ? ROLES.filter((r) => r.value !== 'judge') : ROLES)
    const rows = $derived(judge ? [...parties, { citizenid: judge.id, role: 'judge', name: judge.title }] : parties)

    function update(list) {
        parties = list
        onchange?.()
    }

    function add(value) {
        if (!value) return
        if (!parties.some((p) => p.citizenid === value.id && p.role === role)) update([...parties, { citizenid: value.id, role, name: value.title }])
        pick = null
    }
</script>

{#each rows as p, i (p.citizenid + ':' + p.role)}
    <div class="row flex-wrap">
        <div class="min-w-24 flex-1">
            <RefChip type="person" id={p.citizenid} />
            <p class="sub">{roleLabel(p.role)}</p>
        </div>
        {@render actions?.(p)}
        {#if editing && i < parties.length}
            <button type="button" class="p-1 text-dim hover:text-danger" aria-label="Remove {p.name ?? p.citizenid}" onclick={() => update(parties.filter((_, j) => j !== i))}><Icon name="x" size={14} /></button>
        {/if}
    </div>
{:else}
    <p class="text-sm text-dim">Nobody listed.</p>
{/each}
{#if editing && rows.length < max}
    <div class="grid grid-cols-[minmax(0,2fr)_minmax(0,3fr)] items-end gap-2 pt-1" data-no-draft>
        <Select label="Role" bind:value={role} options={roles} />
        <RecordPicker types={['person']} label="Add a party" bind:value={pick} onchange={add} />
    </div>
{/if}
