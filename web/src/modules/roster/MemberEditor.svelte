<script>
    import { onMount, untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { config } from '$lib/config.js'
    import { getPage } from '$lib/registry.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { explain, mcall, save } from '../management/api.js'
    import Employment from '../pd/Employment.svelte'

    let { row, onclose, onsaved } = $props()
    const target = untrack(() => ({ citizenid: row.citizenid, department: row.department.id }))
    let person = $state(null)
    const training = $derived(person?.can.training && target.department === session.me?.primary && (getPage('pd') ?? getPage('staff')))
    let employment = $state(false)
    let managing = $state(false)
    let section = $state('profile')
    let callsign = $state('')
    let photo = $state(null)
    let manual = $state({})
    let busy = $state(false)
    let error = $state('')
    const sections = [{ value: 'profile', label: 'Profile' }, { value: 'roles', label: 'Department roles' }]
    const changes = $derived((person?.roles ?? []).filter(role => role.editable && manual[role.id] !== role.manual)
        .map(({ id, name, rank, grade }) => ({ id, name, rank, grade, enabled: manual[id] })))
    const profileChanges = $derived({
        ...(callsign.trim() !== (person?.callsign ?? '') ? { callsign: callsign.trim() } : {}),
        ...((photo ?? '') !== (person?.photo ?? '') ? { photo: photo ?? '' } : {}),
    })
    const dirty = $derived(person && (section === 'roles' ? changes.length > 0 : !!Object.keys(profileChanges).length))

    function restore() {
        error = ''
        callsign = person.callsign ?? ''
        photo = person.photo ?? null
        manual = Object.fromEntries(person.roles.map(role => [role.id, role.manual]))
    }
    async function load() {
        busy = true
        error = ''
        employment = false
        try {
            person = await mcall('roster.editor', target)
            section = person.can.profile ? 'profile' : 'roles'
            restore()
            if (training?.id === 'pd' && target.citizenid !== session.me.citizenid && (can('pd.grade') || can('pd.fire'))) {
                // The employer may have a stricter rank rule than the MDT role editor.
                mcall('pd.employment', target).then(info => {
                    employment = !!(info.can.grade || info.can.fire || info.member?.manualRoles?.length)
                }).catch(() => { employment = false })
            }
        } catch (err) {
            person = null
            error = explain(err)
        } finally { busy = false }
    }
    onMount(() => { load() })

    async function leave(next) {
        if (busy || section === next) return
        if (dirty && !await confirm({
            title: 'Discard changes?', body: 'You have unsaved changes for ' + person.name + '.',
            confirm: 'Discard changes', danger: true,
        })) return
        if (next === 'profile' || next === 'roles') {
            restore()
            section = next
        } else if (next === 'employment' && employment) {
            restore()
            managing = true
        } else {
            onclose()
            if (next === 'training' && training) open(training.id, { citizenid: target.citizenid })
        }
    }
    async function submit() {
        if (!dirty || busy) return
        error = ''
        busy = true
        try {
            if (section === 'roles') {
                if (!await save('management.members.save', { ...target, changes }, null)) return
            } else {
                await call('officer.update', {
                    ...target, ...profileChanges, expected: { callsign: person.callsign ?? '', photo: person.photo ?? '' },
                })
            }
            toast((section === 'roles' ? 'Roles' : 'Profile') + ' saved for ' + person.name, 'success')
            onsaved()
            onclose()
        } catch (err) {
            error = explain(err)
        } finally { busy = false }
    }
</script>

{#if managing}
    <Employment department={target.department} citizenid={target.citizenid} onclose={() => managing = false}
        onroles={person.can.roles ? () => { section = 'roles'; managing = false } : null}
        onsaved={() => { onsaved(); onclose() }} />
{:else}
<Modal title="Edit member" width={526} draftKey={false} onclose={() => leave()}>
    {#if person}
        <div class="flex flex-wrap items-center gap-3">
            <Avatar name={person.name} src={person.photo} size={44} />
            <div class="min-w-0 flex-1">
                <h3 class="text-base font-semibold wrap-anywhere">{person.name}</h3>
                <div class="sub"><Dept of={person.department} /><span>{person.role ?? 'Member'}</span><span>{person.citizenid}</span></div>
            </div>
            {#if training?.id === 'pd' && employment}
                <Button size="sm" variant="subtle" disabled={busy} onclick={() => leave('employment')}>Employment</Button>
            {/if}
            {#if training}<Button size="sm" variant="subtle" disabled={busy} onclick={() => leave('training')}>Training file</Button>{/if}
        </div>
        {#if person.can.profile && person.can.roles}
            <Chips options={sections} all={null} value={section} onchange={leave} />
        {/if}
        {#if section === 'profile'}
            <TextField label="Callsign" bind:value={callsign} maxlength={config.callsignLength} disabled={busy} onenter={submit} />
            <p class="-mt-1 text-[13px] text-muted">Letters, numbers, spaces and dashes. Leave blank to clear.</p>
            <ImageField purpose="officer.photo" bind:value={photo} size={88} disabled={busy} />
        {:else}
            <p class="text-sm text-muted">Individual roles change MDT access. Roles linked to a job grade follow that grade.</p>
            <div class="roles">
                {#each person.roles as role (role.id)}
                    <label class:protected={!role.editable}>
                        <input type="checkbox" aria-label={role.name} disabled={busy || !role.editable}
                            checked={manual[role.id] || (role.grade && !role.manual)}
                            onchange={event => manual[role.id] = event.currentTarget.checked} />
                        <span class="min-w-0 flex-1 wrap-anywhere">{role.name}</span>
                        <span class="text-[13px] text-muted">
                            {#if role.grade && role.manual}{manual[role.id] ? 'Job grade + individual' : 'Job grade remains'}
                            {:else if role.grade}Job grade
                            {:else if !role.editable}Protected rank
                            {:else if manual[role.id] !== role.manual}<span class="change">{manual[role.id] ? 'Adding' : 'Removing'}</span>
                            {:else if role.manual}Individual
                            {:else}Rank {role.rank}{/if}
                        </span>
                    </label>
                {:else}
                    <p class="text-sm text-muted">No department roles are configured.</p>
                {/each}
            </div>
        {/if}
    {:else if busy}
        <p class="text-sm text-dim" role="status">Loading member…</p>
    {/if}
    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button size="sm" variant="subtle" disabled={busy} onclick={load}>Reload member</Button></div>
    {/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={() => leave()}>Cancel</Button>
        {#if person}
            <Button disabled={busy || !dirty} onclick={submit}>{busy ? 'Saving…' : section === 'roles' ? 'Save roles' : 'Save profile'}</Button>
        {/if}
    {/snippet}
</Modal>
{/if}

<style>
    .roles label { display: flex; gap: 12px; align-items: center; padding: 11px 6px; font-size: 14px; border-top: 1px solid var(--line); }
    .roles input { accent-color: var(--tone-blue); width: 17px; height: 17px; flex-shrink: 0; }
    .roles label:not(.protected) { cursor: pointer; }
    .roles label:not(.protected):hover { background: var(--card-hover); }
    .protected { color: var(--text-muted); }
    .change { color: var(--tone-amber); }
</style>
