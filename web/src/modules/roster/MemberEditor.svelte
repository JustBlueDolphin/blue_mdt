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
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { administratorSummary, explain, mcall, save } from '../management/api.js'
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
    let removalJobs = $state({})
    let busy = $state(false)
    let checkingRoles = $state(false)
    let error = $state('')
    const sections = [{ value: 'profile', label: 'Profile' }, { value: 'roles', label: 'Department roles' }]
    // Keep the roster's concurrency fields intact. "grade" means the automatic department base.
    const roles = $derived([...(person?.roles ?? [])].sort((a, b) =>
        Number(b.grade) - Number(a.grade) || a.name.localeCompare(b.name)))
    const editable = role => role.editable && (role.manual || (!role.grade && role.admin != null))
    const pending = $derived(roles.filter(role => editable(role) && manual[role.id] !== role.manual))
    const changes = $derived(pending
        .map(({ id, name, rank, grade, jobs }) => ({
            id, name, rank, grade, enabled: manual[id],
            ...(!manual[id] && (jobs?.length ? { revokeJob: removalJobs[id] } : { expectedJobs: false })),
        })))
    const missingJob = $derived(section === 'roles' && pending.some(r => r.manual && r.jobs?.length && !removalJobs[r.id]))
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
        removalJobs = Object.fromEntries(person.roles.map(role => [role.id, role.jobs?.length === 1 ? role.jobs[0] : null]))
    }
    async function showRoles() {
        section = 'roles'
        // The roster may omit the administrator flag. Resolve it by ID before offering a new assignment.
        if (person.roles.every(role => role.admin != null)) return
        checkingRoles = true
        try {
            const { departments } = await mcall('management.overview')
            const details = departments.find(dept => dept.id === target.department)?.roles ?? []
            for (const role of person.roles) {
                const item = details.find(item => item.id === role.id)
                if (item && item.name === role.name && item.rank === role.rank) role.admin = item.admin
            }
            if (person.roles.some(role => role.admin == null)) error = explain('stale')
        } catch (err) {
            error = explain(err)
        } finally { checkingRoles = false }
    }
    async function load() {
        busy = true
        error = ''
        employment = false
        try {
            person = await mcall('roster.editor', target)
            restore()
            if (person.can.profile) section = 'profile'
            else await showRoles()
            if (training?.id === 'pd' && target.citizenid !== session.me.citizenid && (can('pd.grade') || can('pd.fire'))) {
                // Employment actions have separate access checks.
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
        if (busy || checkingRoles || section === next) return
        if (dirty && !await confirm({
            title: 'Discard changes?', body: 'You have unsaved changes for ' + person.name + '.',
            confirm: 'Discard changes', danger: true,
        })) return
        if (next === 'profile' || next === 'roles') {
            restore()
            if (next === 'roles') await showRoles()
            else section = next
        } else if (next === 'employment' && employment) {
            restore()
            managing = true
        } else {
            onclose()
            if (next === 'training' && training) open(training.id, { citizenid: target.citizenid })
        }
    }
    async function reviewRoles() {
        const admins = pending.filter(role => manual[role.id] && role.admin)
        const removing = pending.filter(role => role.manual && !role.jobs?.length)
        const summary = []
        if (admins.length) summary.push('Grant ' + admins.map(role => role.name).join(', ') + '. ' + administratorSummary)
        if (removing.length) summary.push('Remove ' + removing.map(role => role.name).join(', ') +
            '. Any unrestricted assignment will end. Reassigning requires a qualifying department job.')
        return !summary.length || confirm({
            title: 'Change access for ' + person.name + '?', body: summary.join(' '),
            confirm: admins.length ? 'Grant administrator access' : 'Save roles', danger: true,
        })
    }
    async function submit() {
        if (!dirty || busy || checkingRoles || missingJob) return
        error = ''
        busy = true
        try {
            if (section === 'roles') {
                if (!await reviewRoles()) return
                if (!await save('management.members.save', { ...target, changes }, null)) return
            } else {
                const updated = await call('officer.update', {
                    ...target, ...profileChanges, expected: { callsign: person.callsign ?? '', photo: person.photo ?? '' },
                })
                if (updated === false) { error = 'Could not save the profile. Try again.'; return }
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
        onroles={person.can.roles && roles.some(r => r.manual && editable(r)) ? () => { managing = false; showRoles() } : null}
        onsaved={() => { onsaved(); onclose() }} />
{:else}
<Modal title="Edit member" width={526} draftKey={false} onclose={() => leave()}>
    {#if person}
        <div class="flex flex-wrap items-center gap-3">
            <Avatar name={person.name} src={person.photo} size={44} />
            <div class="min-w-0 flex-1">
                <h3 class="text-base font-semibold wrap-anywhere">{person.name}</h3>
                <div class="sub"><Dept of={person.department} />{#if person.jobTitle}<span>{person.jobTitle}</span>{/if}<span>{person.citizenid}</span></div>
            </div>
            {#if training?.id === 'pd' && employment}
                <Button size="sm" variant="subtle" disabled={busy || checkingRoles} onclick={() => leave('employment')}>Employment</Button>
            {/if}
            {#if training}<Button size="sm" variant="subtle" disabled={busy || checkingRoles} onclick={() => leave('training')}>Training file</Button>{/if}
        </div>
        {#if person.can.profile && person.can.roles}
            <Chips options={sections} all={null} value={section} onchange={leave} />
        {/if}
        {#if section === 'profile'}
            <TextField label="Callsign" bind:value={callsign} maxlength={config.callsignLength} disabled={busy} onenter={submit} />
            <p class="-mt-1 text-[13px] text-muted">Letters, numbers, spaces and dashes. Leave blank to clear.</p>
            <ImageField purpose={target.citizenid === session.me?.citizenid ? 'officer.photo' : 'officer.managed'}
                bind:value={photo} size={88} disabled={busy} />
        {:else if checkingRoles}
            <p class="text-sm text-dim" role="status">Loading role details…</p>
        {:else}
            <p class="text-sm text-muted">Roles control MDT access. They don’t change job titles or pay. New assignments apply only to this employee’s current qualifying jobs.</p>
            {#if pending.some(role => role.admin && manual[role.id])}
                <p class="notice" style:--tone="var(--tone-amber)">{administratorSummary}</p>
            {/if}
            <div class="roles">
                {#each roles as role (role.id)}
                    <label class:protected={!editable(role)}>
                        <input type="checkbox" disabled={busy || !editable(role)}
                            checked={manual[role.id] || (role.grade && !role.manual)}
                            onchange={event => manual[role.id] = event.currentTarget.checked} />
                        <span class="min-w-0 flex-1 wrap-anywhere">
                            <span class="flex flex-wrap items-center gap-2">
                                {role.name}
                                {#if role.admin}<Badge status={{ label: 'Administrator', tone: 'amber' }} />{/if}
                            </span>
                            {#if role.grade}
                                <span class="sub">{role.manual && !manual[role.id] ? 'Automatic base role stays' : 'Automatic base role'}</span>
                            {/if}
                            {#if role.manual}
                                <span class="sub">{role.jobs?.length ? 'Assigned for ' + role.jobs.join(', ') : 'Assigned individually'}</span>
                            {/if}
                        </span>
                        {#if manual[role.id] !== role.manual}
                            <span class="change text-[13px]">{manual[role.id] ? 'Adding' : 'Removing assignment'}</span>
                        {:else if !editable(role) && (!role.grade || role.manual)}
                            <span class="text-[13px] text-muted">Read only</span>
                        {/if}
                    </label>
                    {#if role.manual && !manual[role.id] && role.jobs?.length > 1}
                        <div class="mb-3 ml-7">
                            <Select label={'Remove ' + role.name + ' from'} placeholder="Choose a job" disabled={busy}
                                options={role.jobs.map(job => ({ value: job, label: job }))} bind:value={removalJobs[role.id]}
                                hint="The employee keeps this role for their other jobs." />
                        </div>
                    {/if}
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
        <Button variant="subtle" disabled={busy || checkingRoles} onclick={() => leave()}>Cancel</Button>
        {#if person}
            <Button disabled={busy || checkingRoles || !dirty || missingJob} onclick={submit}>{busy && !checkingRoles ? 'Saving…' : section === 'roles' ? 'Save roles' : 'Save profile'}</Button>
        {/if}
    {/snippet}
</Modal>
{/if}

<style>
    .roles label { display: flex; gap: 12px; align-items: center; padding: 11px 6px; font-size: 14px; border-top: 1px solid var(--line); }
    .roles input { accent-color: var(--tone-amber); width: 17px; height: 17px; flex-shrink: 0; }
    .roles label:not(.protected) { cursor: pointer; }
    .roles label:not(.protected):hover { background: var(--card-hover); }
    .protected { color: var(--text-muted); }
    .change { color: var(--tone-amber); }
</style>
