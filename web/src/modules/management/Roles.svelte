<script>
    import { Button } from '$kit'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Field from '$lib/components/Field.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { ago } from '$lib/format.js'
    import { getPage } from '$lib/registry.js'
    import { open } from '$lib/router.svelte.js'
    import { can } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import ColourField from './ColourField.svelte'
    import Setting from './Setting.svelte'
    import { administratorSummary, explain, mcall, save } from './api.js'

    let { overview, dept = null, version = 0 } = $props()

    let editing = $state(null)
    let original = $state('')
    let grant = $state(null)
    let removing = $state.raw(null)
    let removalJob = $state(null)
    let busy = $state(false)
    let members = $state.raw(null)
    let membersPage = $state(1)
    let membersError = $state('')
    let request = 0
    const PER_PAGE = 25
    const pageSize = $derived(members?.perPage || PER_PAGE)

    // The API calls delegation priority "rank". It never determines the list order or permission grants.
    const roles = $derived([...(dept?.roles ?? [])].sort((a, b) =>
        Number(!!b.defaultRole) - Number(!!a.defaultRole) || a.name.localeCompare(b.name)))
    const base = $derived(roles.find(role => role.defaultRole))
    const limit = $derived(overview.superadmin ? 1000 : (dept?.rank ?? -1) - 1)
    const reachable = role => role && role.rank <= limit
    const canCreate = $derived(dept?.can.roles && limit >= 0)
    const canSetBase = $derived(dept?.roleBased && overview.superadmin)
    const current = $derived(roles.find(role => role.id === editing?.id))
    const otherBase = $derived(base && base.id !== editing?.id)
    const stale = $derived(editing?.id && (!current || JSON.stringify(roleFields(current)) !== original))
    const duplicate = $derived(editing && roles.some(role => role.id !== editing.id &&
        role.name.toLowerCase() === editing.name.trim().toLowerCase()))
    const priorityValid = $derived(editing && Number.isInteger(editing.rank) && editing.rank >= 0 && editing.rank <= limit)
    const canSave = $derived(canCreate && editing?.name.trim() && !duplicate && !stale && priorityValid &&
        (!editing.id || reachable(current)) && JSON.stringify(editing) !== original &&
        (canSetBase || editing.defaultRole === !!current?.defaultRole) &&
        !(editing.defaultRole && (editing.admin || otherBase)))

    const canAssign = $derived(dept?.can.assign && dept.jobs.length > 0)
    const assignable = $derived(roles.filter(role => canAssign && reachable(role) && !role.defaultRole))
    const options = $derived(assignable.map(role => ({ value: role.id, label: role.name })))
    const selected = $derived(assignable.find(role => role.id === grant?.role))
    const searchType = $derived(can('officers.view') ? 'officer' : can('people.view') ? 'person' : null)
    const citizenid = $derived(grant?.byId ? grant.citizenid.trim().toUpperCase() : grant?.person?.id)
    const validId = $derived(citizenid && /^[A-Za-z0-9]{1,50}$/.test(citizenid))
    const canGrant = $derived(selected && validId)
    // Only the server can tell which jobs still qualify, even for assignments on this page.
    const coverage = $derived(canGrant && grant.result?.role === selected.id && grant.result.citizenid === citizenid &&
        grant.result.version === version && grant.result.admin === !!selected.admin ? grant.result : null)
    const missing = $derived(coverage?.jobs ? coverage.qualifyingJobs.filter(job => !coverage.jobs.includes(job)) : [])
    const covered = $derived(coverage?.jobs ? coverage.qualifyingJobs.filter(job => coverage.jobs.includes(job)) : [])
    const inactive = $derived(coverage?.jobs ? coverage.jobs.filter(job => !coverage.qualifyingJobs.includes(job)) : [])
    function jobLabel(name) {
        const label = overview.jobs.find(job => job.name === name)?.label
        return label && label.toLowerCase() !== name.toLowerCase() ? label + ' (' + name + ')' : label || name
    }

    async function loadMembers() {
        if (!dept) return
        const id = ++request
        const page = membersPage
        membersError = ''
        try {
            const result = await mcall('management.members', { department: dept.id, page, perPage: PER_PAGE })
            if (id !== request) return
            const last = Math.max(1, Math.ceil(result.total / (result.perPage || PER_PAGE)))
            if (page > last) membersPage = last
            else members = result
        } catch (err) {
            if (id === request) membersError = explain(err)
        }
    }

    $effect(() => {
        version
        loadMembers()
        return () => { request++ }
    })

    function roleFields(role) {
        return {
            id: role?.id ?? null, name: role?.name ?? '', rank: role?.rank ?? Math.min(1, limit),
            colour: role?.colour ?? '', admin: !!role?.admin, defaultRole: !!role?.defaultRole,
        }
    }

    function edit(role) {
        editing = roleFields(role)
        original = JSON.stringify(editing)
    }

    async function saveRole() {
        if (busy || !canSave) return
        const { id, name, rank, colour, admin, defaultRole } = editing
        const effects = []
        if (admin && !current?.admin) effects.push('Anyone assigned this role will become an administrator. ' + administratorSummary)
        if (!admin && current?.admin) effects.push('Everyone assigned this role will lose its administrator access.')
        const baseChanged = defaultRole !== !!current?.defaultRole
        if (baseChanged) effects.push(defaultRole
            ? 'Every qualifying ' + dept.short + ' employee will receive this role automatically.'
            : 'Employees will lose this automatic role. Individual assignments will stay in place.')
        busy = true
        try {
            if (effects.length && !await confirm({
                title: 'Change access for ' + name.trim() + '?', body: effects.join(' '),
                confirm: admin ? 'Enable administrator' : baseChanged ? 'Change base role' : 'Remove administrator access',
                danger: admin || !!current?.admin || !defaultRole,
            })) return
            if (!canSave) return
            const done = await save('management.role.save', {
                id, department: dept.id, name: name.trim(), rank, colour, admin, defaultRole,
            }, id ? 'Role saved' : 'Role created')
            if (done) editing = null
        } finally { busy = false }
    }

    async function removeRole(role) {
        if (busy || stale || !reachable(role) || !dept.can.roles || (role.defaultRole && !canSetBase)) return
        busy = true
        try {
            const ok = await confirm({
                title: 'Delete ' + role.name + '?',
                body: (role.defaultRole ? 'Employees will lose their automatic base role. ' : '') +
                    'This deletes the role, its permissions and every assignment. Job titles and pay stay the same.',
                confirm: 'Delete role', danger: true,
            })
            if (ok && !stale && await save('management.role.delete', { id: role.id }, 'Role deleted')) editing = null
        } finally { busy = false }
    }

    function assign(role) {
        grant = { role: role?.id ?? null, person: null, citizenid: '', byId: !searchType }
    }

    async function give(extend = false) {
        if (busy || !canGrant) return
        const role = selected
        const target = citizenid
        const reviewed = coverage
        if (extend && !missing.length) return
        const seen = version
        busy = true
        try {
            if (extend) {
                if (!await confirm({
                    title: 'Extend ' + role.name + ' for ' + target + '?',
                    body: 'Add ' + missing.map(jobLabel).join(', ') + '. Keep the existing assignment for ' +
                        reviewed.jobs.map(jobLabel).join(', ') + '.' + (role.admin ? ' ' + administratorSummary : ''),
                    confirm: 'Extend assignment', danger: !!role.admin,
                }) || coverage !== reviewed) return
            } else if (role.admin && !await confirm({
                title: 'Assign ' + role.name + ' to ' + target + '?', body: administratorSummary,
                confirm: 'Grant administrator access', danger: true,
            })) return
            if (!canGrant || selected.id !== role.id || selected.admin !== role.admin || citizenid !== target || seen !== version) return
            grant.result = null
            const result = await save('management.members.grant', {
                role: role.id, citizenid: target, expectedAdmin: !!role.admin,
                ...(extend && { expectedJobs: reviewed.jobs, extendJobs: reviewed.qualifyingJobs }),
            }, null)
            if (result?.changed === false) {
                grant.result = { ...result, role: role.id, citizenid: target, version: seen }
            } else if (result?.changed) {
                toast(result.jobs ? 'Role assigned for ' + result.qualifyingJobs.map(jobLabel).join(', ') : 'Unrestricted role assigned', 'success')
                grant = null
                membersPage = 1
            }
        } finally { busy = false }
    }

    function chooseRemoval(row) {
        removing = { ...row, department: dept.id }
        removalJob = row.jobs?.length > 1 ? null : ''
    }

    const removalRole = $derived(roles.find(role => role.id === removing?.role))
    const canRemove = $derived(removing && removing.department === dept?.id &&
        dept?.can.assign && reachable(removalRole) && removalJob !== null)
    async function revoke() {
        if (busy || !canRemove) return
        const { role, citizenid, jobs } = removing
        busy = true
        try {
            const done = await save('management.members.revoke', {
                role, citizenid, expectedJobs: jobs ?? false, ...(removalJob && { revokeJob: removalJob }),
            }, removalJob ? 'Assignment removed for ' + jobLabel(removalJob) : 'Assignment removed')
            if (done) removing = null
        } finally { busy = false }
    }
</script>

{#if !dept}
    <p class="text-sm text-dim">Create a department first.</p>
{:else}
    <div class="cols">
        <div class="col-span-full">
            <Card title="Roles" count={roles.length}>
                {#snippet actions()}
                    {#if canCreate}
                        <Button size="sm" disabled={busy} onclick={() => edit()}><Icon name="plus" size={15} /> New role</Button>
                    {/if}
                {/snippet}
                <p class="text-[13px] text-muted">Each role has its own MDT permissions. Promotions never add extra roles. Role names don’t change job titles or pay.</p>
                {#if dept.roleBased && !base && roles.length}
                    <p class="text-[13px] text-muted">No automatic base role is set. {canSetBase && canCreate ? 'Edit a role to give it to all qualifying employees.' : 'Only a super-admin can choose one.'}</p>
                {/if}
                {#each roles as role (role.id)}
                    <div class="row flex-wrap">
                        <div class="flex min-w-0 flex-1 basis-48 flex-wrap items-center gap-2 wrap-anywhere">
                            {#if role.colour}<span class="size-2 shrink-0 rounded-full" style:background={role.colour}></span>{/if}
                            <span class="text-[15px] font-semibold">{role.name}</span>
                            {#if role.defaultRole}<Badge status={{ label: 'Automatic base role', tone: 'green' }} />{/if}
                            {#if role.admin}<Badge status={{ label: 'Administrator', tone: 'amber' }} />{/if}
                            {#if !reachable(role) && (dept.can.roles || dept.can.assign)}
                                <span class="inline-flex items-center gap-1 text-[13px] text-dim"><Icon name="lock" size={13} /> Protected</span>
                            {/if}
                        </div>
                        <div role="group" aria-label={role.name} class="flex flex-wrap items-center gap-1">
                            {#if canAssign && reachable(role) && !role.defaultRole}
                                <Button variant="subtle" size="sm" disabled={busy} onclick={() => assign(role)}>Assign</Button>
                            {/if}
                            <Button variant="subtle" size="sm" onclick={() => open('permissions', { department: dept.id, role: role.id })}>Permissions</Button>
                            {#if dept.can.roles && reachable(role)}
                                <Button variant="subtle" size="sm" disabled={busy} onclick={() => edit(role)}>Edit</Button>
                            {/if}
                        </div>
                    </div>
                {:else}
                    <p class="text-sm text-dim">No roles yet.{canCreate ? ' Create one, then choose its permissions.' : ''}</p>
                {/each}
            </Card>

            <Card title="Individual assignments" count={members?.total ?? null}>
                {#snippet actions()}
                    {#if options.length}
                        <Button size="sm" variant="subtle" disabled={busy} onclick={() => assign()}>Assign role</Button>
                    {/if}
                {/snippet}
                {#if !dept.jobs.length}
                    <p class="text-[13px] text-muted">Link a job in Department before assigning roles.</p>
                {:else if dept.can.assign && !options.length}
                    <p class="text-[13px] text-muted">No roles are available for you to assign individually.</p>
                {:else}
                    <p class="text-[13px] text-muted">Job-specific assignments apply while a listed job is active and still qualifies. Later jobs aren’t added automatically.</p>
                {/if}
                {#if membersError}
                    <p class="text-sm text-danger" role="alert">{membersError}</p>
                    <div><Button size="sm" variant="subtle" onclick={loadMembers}>Try again</Button></div>
                {:else if !members || members.page !== membersPage}
                    <p class="text-sm text-dim" role="status">Loading assignments…</p>
                {:else if members.total === 0}
                    <p class="text-sm text-dim">No individual assignments yet.</p>
                {:else}
                    {#each members.rows as row (row.role + ':' + row.citizenid)}
                        {@const role = roles.find(role => role.id === row.role)}
                        <div class="row flex-wrap" role="group" aria-label={row.name + ' · ' + row.roleName}>
                            <div class="min-w-0 flex-1 basis-40 wrap-anywhere">
                                {#if can('officers.view') && getPage('officer')}
                                    <button class="text-left text-sm font-semibold hover:underline" onclick={() => open('officer', { citizenid: row.citizenid })}>{row.name}</button>
                                {:else}
                                    <span class="text-sm font-semibold">{row.name}</span>
                                {/if}
                                <p class="sub">{row.citizenid}</p>
                            </div>
                            <div class="min-w-0 flex-1 basis-44 wrap-anywhere">
                                <p class="text-sm font-semibold">{row.roleName}</p>
                                {#if Array.isArray(row.jobs)}
                                    <p class="sub">{row.jobs.length ? 'Jobs · ' + row.jobs.map(jobLabel).join(', ') : 'No jobs in scope'}</p>
                                {:else}
                                    <p class="sub" style:color="var(--tone-amber)">Unrestricted until removed</p>
                                {/if}
                            </div>
                            <p class="sub min-w-0 flex-1 basis-36 wrap-anywhere">
                                {#if row.grantedBy}<span>Assigned by {row.grantedBy}</span>{/if}
                                {#if row.at}<span>{ago(row.at)}</span>{/if}
                            </p>
                            {#if dept.can.assign && reachable(role)}
                                <Button variant="danger" size="sm" disabled={busy} onclick={() => chooseRemoval(row)}>Remove</Button>
                            {/if}
                        </div>
                    {/each}
                    {#if members.total > pageSize}
                        <Pagination page={membersPage} perPage={pageSize} total={members.total} onchange={page => membersPage = page} />
                    {/if}
                {/if}
            </Card>
        </div>
    </div>
{/if}

{#if editing}
    <Modal title={editing.id ? 'Edit role' : 'New role'} width={500} draftKey={false} onclose={() => { if (!busy) editing = null }}>
        <div class="flex gap-3">
            <TextField class="flex-1" label="Role name" placeholder="BCSO or Command" bind:value={editing.name}
                maxlength={48} disabled={busy} error={duplicate ? 'This department already has a role with that name.' : null} />
            <ColourField bind:value={editing.colour} disabled={busy} />
        </div>
        <p class="text-[13px] text-muted">Set this role’s access in Permissions. The name has no effect on job title or pay.</p>
        {#if canSetBase}
            <fieldset disabled={busy || otherBase || editing.admin} class="disabled:opacity-60">
                <Setting label="Automatic base role" checked={editing.defaultRole} onchange={value => editing.defaultRole = value} />
            </fieldset>
            <p class="text-[13px] text-muted">
                {#if otherBase}Only one base role is allowed. Turn it off for {base.name} first.
                {:else if editing.admin}An administrator role can’t be the base role.
                {:else}All qualifying {dept.short} employees receive this role automatically.{/if}
            </p>
        {:else if editing.defaultRole}
            <p class="text-sm text-muted">Only a super-admin can turn off automatic assignment for this role.</p>
        {/if}
        <fieldset disabled={busy || editing.defaultRole} class="disabled:opacity-60">
            <Setting label="Administrator" checked={editing.admin} onchange={value => editing.admin = value} />
        </fieldset>
        {#if editing.defaultRole}
            <p class="text-[13px] text-muted">A base role can’t grant administrator access.</p>
        {:else}
            <p class="text-[13px] text-muted" class:notice={editing.admin} style:--tone="var(--tone-amber)">{administratorSummary}</p>
        {/if}
        <details>
            <summary tabindex="0" class="label cursor-pointer">Advanced{#if !priorityValid}<span class="ml-2 text-danger">Check priority</span>{/if}</summary>
            <Field class="mt-3" label="Delegation priority" error={!priorityValid ? 'Enter a whole number from 0 to ' + limit + '.' : null}
                hint="Managers can only edit or assign roles below their own priority. A higher value adds no permissions.">
                <input class="h-9 w-28 px-3 text-sm" type="number" min="0" max={limit} step="1" bind:value={editing.rank} disabled={busy} />
            </Field>
        </details>
        {#if stale}<p role="alert" class="text-sm text-danger">This role changed. Close the editor and reopen it to review the latest settings.</p>{/if}
        {#snippet footer()}
            {#if current && reachable(current) && dept.can.roles && (!current.defaultRole || canSetBase)}
                <Button class="mr-auto" variant="danger" disabled={busy || stale} onclick={() => removeRole(current)}>Delete role</Button>
            {/if}
            <Button variant="subtle" disabled={busy} onclick={() => editing = null}>Cancel</Button>
            <Button disabled={busy || !canSave} onclick={saveRole}>{editing.id ? 'Save changes' : 'Create role'}</Button>
        {/snippet}
    </Modal>
{/if}

{#if removing && removing.department === dept?.id}
    <Modal title={'Remove ' + removing.roleName + ' from ' + removing.name + '?'} width={480} draftKey={false} onclose={() => { if (!busy) removing = null }}>
        {#if removing.jobs?.length > 1}
            <Select label="Remove assignment from" placeholder="Choose a job" bind:value={removalJob} disabled={busy}
                options={[...removing.jobs.map(job => ({ value: job, label: jobLabel(job) })), { value: '', label: 'All listed jobs' }]} />
            {#if removalJob}
                <p class="text-sm text-muted">They keep this role for {removing.jobs.filter(job => job !== removalJob).map(jobLabel).join(', ')}.</p>
            {:else}
                <p class="text-sm text-muted">This role currently covers {removing.jobs.map(jobLabel).join(', ')}.</p>
            {/if}
        {:else if removing.jobs?.length}
            <p class="text-sm text-muted">This removes the assignment for {jobLabel(removing.jobs[0])}.</p>
        {:else}
            <p class="text-sm text-muted">This removes an unrestricted assignment. A new assignment will require a qualifying department job.</p>
        {/if}
        {#if removalRole?.defaultRole}<p class="text-sm text-muted">Qualifying employees keep the automatic base role.</p>{/if}
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => removing = null}>Cancel</Button>
            <Button variant="danger" disabled={busy || !canRemove} onclick={revoke}>Remove assignment</Button>
        {/snippet}
    </Modal>
{/if}

{#if grant}
    <Modal title="Assign role" width={480} draftKey={false} onclose={() => { if (!busy) grant = null }}>
        {#if grant.byId}
            <TextField label="Citizen ID" bind:value={grant.citizenid} maxlength={50} disabled={busy} onenter={() => give()}
                error={citizenid && !validId ? 'Use only letters and numbers.' : null} />
        {:else}
            <RecordPicker label="Employee" types={[searchType]} bind:value={grant.person} placeholder="Search by name or citizen ID" disabled={busy} />
        {/if}
        {#if searchType}
            <div class="flex flex-wrap items-center justify-between gap-2">
                <Button size="sm" variant="subtle" disabled={busy} onclick={() => grant.byId = !grant.byId}>{grant.byId ? 'Search by name' : 'Enter citizen ID'}</Button>
                {#if !grant.byId && citizenid}<span class="text-[13px] text-muted">{citizenid}</span>{/if}
            </div>
        {/if}
        <Select label="Role" bind:value={grant.role} {options} placeholder="Choose a role" disabled={busy} />
        <p class="text-sm text-muted">New assignments cover current qualifying {dept.short} jobs. Adding jobs to an active assignment requires a separate review.</p>
        {#if selected?.admin}<p class="notice" style:--tone="var(--tone-amber)">{administratorSummary}</p>{/if}
        {#if coverage}
            <div class="rounded-box-sm bg-well p-3 text-sm wrap-anywhere" role="status">
                <strong>No changes made.</strong>
                {#if coverage.jobs}
                    <p>Already covered · {covered.map(jobLabel).join(', ')}</p>
                    {#if missing.length}<p>Not covered · {missing.map(jobLabel).join(', ')}</p>{/if}
                    {#if inactive.length}<p>Listed but no longer qualifying · {inactive.map(jobLabel).join(', ')}</p>{/if}
                {:else}
                    <p>This assignment has no job restriction. Remove it first to limit the role to current jobs.</p>
                {/if}
            </div>
        {/if}
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => grant = null}>{coverage ? 'Close' : 'Cancel'}</Button>
            {#if missing.length}
                <Button disabled={busy} onclick={() => give(true)}>Review extension</Button>
            {:else}
                <Button disabled={busy || !canGrant} onclick={() => give()}>{coverage ? 'Check again' : 'Assign role'}</Button>
            {/if}
        {/snippet}
    </Modal>
{/if}
