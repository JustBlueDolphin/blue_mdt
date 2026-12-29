<script>
    import { onMount, untrack } from 'svelte'
    import { Button } from '$kit'
    import { toast } from '$lib/ui.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Field from '$lib/components/Field.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import { trainingCall } from './scope.js'
    import { problem } from './common.js'

    let { department, citizenid = null, onclose, onsaved, onroles } = $props()

    // Hold one person and one grade snapshot until the user explicitly reloads.
    const target = untrack(() => ({ department, citizenid }))
    const hiring = !target.citizenid
    let data = $state(null)
    let loading = $state(true)
    let saving = $state(false)
    let candidate = $state(null)
    let grade = $state(null)
    let search = $state('')
    let reason = $state('')
    let dismissing = $state(false)
    let confirmed = $state(false)
    let error = $state('')
    const person = $derived(hiring ? candidate : data?.member)
    const candidates = $derived((data?.candidates ?? []).filter(row =>
        (row.name + ' ' + row.citizenid).toLowerCase().includes(search.trim().toLowerCase())))
    const choices = $derived((data?.grades ?? []).filter(g => g.level !== person?.grade)
        .map(g => ({ value: g.level, label: g.name + ' · Grade ' + g.level })))
    const next = $derived(data?.grades?.find(g => g.level === grade))
    const demoting = $derived(next && next.level < person?.grade)
    const operation = $derived(hiring ? 'hire' : dismissing ? 'fire' : 'grade')
    const canSubmit = $derived(!saving && !loading && !error && person && data?.can[operation] &&
        [...reason.trim()].length >= 3 && (hiring || (dismissing ? confirmed : next)))
    const errors = {
        no_permission: 'Go on duty with this police job. You need both the MDT permission and employer authority for this action.',
        not_found: 'This person is no longer available in your department.',
        above_rank: 'You can only manage lower job grades. Check for protected administrators and grades with boss or bank access.',
        bad_request: 'Check the officer, grade and reason before trying again.',
        stale: 'Employment details changed. Reload and review the current details.',
        too_far: 'The candidate is no longer nearby. Meet them and refresh the list.',
        hire_declined: 'The candidate did not accept. No job was added.',
        hire_unavailable: 'Hiring is unavailable. Check the entry grade and hiring service for this department.',
        max_jobs: 'The candidate has no free job slots. They kept all existing jobs.',
        busy: 'Another offer or job change is pending. Check the record again in a moment.',
        already_employed: 'This candidate already holds this job.',
        manual_roles: 'An individual MDT assignment is blocking dismissal. Reload employment to check which roles need to be cleared.',
        employment_failed: 'The job service could not confirm the change. Reload the record before trying again.',
        session_changed: 'Your session changed. Check the current job before trying again.',
    }
    const message = err => errors[err?.code ?? err] ?? problem(err)
    function reset() {
        reason = error = ''
        grade = null
        confirmed = dismissing = false
    }
    async function load() {
        loading = true
        data = candidate = null
        search = ''
        reset()
        try {
            data = await trainingCall('employment', hiring ? { department: target.department, candidates: true } : target)
            if (hiring && !data.can.hire) error = message(data.hireUnavailable || 'no_permission')
        } catch (err) {
            error = message(err)
        } finally {
            loading = false
        }
    }
    onMount(() => { load() })
    function close() { if (!saving) onclose() }
    async function submit() {
        if (!canSubmit) return
        saving = true
        const { name, citizenid } = person
        const changes = hiring ? { source: person.source }
            : { expectedGrade: person.grade, ...(dismissing ? { confirm: true } : { grade }) }
        try {
            const result = await trainingCall(operation, { department: target.department, citizenid, reason: reason.trim(), ...changes })
            if (result?.dutyUnconfirmed) toast('Rank saved. Check ' + name + '’s duty status with the officer.', 'error')
            else toast(hiring ? name + ' joined ' + data.job.label : dismissing ? name + ' was dismissed from ' + data.job.label
                : name + ' is now ' + next.name, 'success')
            onsaved({ action: operation, citizenid })
        } catch (err) {
            error = hiring && err?.code === 'hire_unavailable'
                ? 'The candidate was unavailable or the offer timed out. Refresh before sending another offer.'
                : message(err)
        } finally {
            saving = false
        }
    }
</script>

<Modal title={hiring ? 'Hire officer' : dismissing ? 'Dismiss officer' : 'Employment'} width={520} draftKey={false} onclose={close}>
    {#if loading}
        <p class="text-sm text-muted" role="status">{hiring ? 'Checking nearby candidates…' : 'Checking employment…'}</p>
    {:else if hiring && data?.can.hire && !candidate}
        <div class="flex flex-wrap items-center gap-2">
            <div class="min-w-0 flex-1">
                <h3 class="font-semibold wrap-anywhere">{data.job.label} · {data.job.name}</h3>
                <p class="text-sm text-muted">Candidates within {data.hireRange} m · Entry grade {data.hireGrade.name}</p>
            </div>
            <Button variant="subtle" size="sm" onclick={load}>Refresh</Button>
        </div>
        {#if data.candidates?.length}
            {#if data.candidates.length > 5}
                <SearchInput bind:value={search} placeholder="Find a nearby candidate" />
            {/if}
            <div>
                {#each candidates as row (row.citizenid)}
                    <button class="row" onclick={() => candidate = row}>
                        <Avatar name={row.name} size={36} />
                        <span class="flex-1 min-w-0">
                            <strong class="block text-sm wrap-anywhere">{row.name}</strong>
                            <span class="sub">{row.citizenid}</span>
                        </span>
                    </button>
                {:else}
                    <p class="text-sm text-muted" role="status">No candidates match this search.</p>
                {/each}
            </div>
        {:else}
            <p class="text-sm text-muted" role="status">No eligible candidates for {data.job.name} within {data.hireRange} m. Ask the candidate to move closer and refresh.</p>
        {/if}
    {:else if data && person}
        <div class="flex flex-wrap items-center gap-3">
            <Avatar name={person.name} size={42} />
            <div class="min-w-0 flex-1">
                <h3 class="text-base font-semibold wrap-anywhere">{person.name}</h3>
                <div class="sub"><span>{person.citizenid}</span><span>{data.job.label}</span></div>
            </div>
            {#if hiring}
                <Button variant="subtle" size="sm" disabled={saving} onclick={() => { candidate = null; reset() }}>Change candidate</Button>
            {:else if dismissing}
                <Button variant="subtle" size="sm" disabled={saving} onclick={reset}>Back</Button>
            {/if}
        </div>
        <div class="grade">
            <span class="text-muted">{hiring ? 'Starting job grade' : 'Current job grade'}</span>
            <strong>{hiring ? data.hireGrade.name : person.gradeName} · Grade {hiring ? data.hireGrade.level : person.grade}</strong>
        </div>
        {#if hiring}
            <p class="text-sm text-muted">The candidate must accept the offer for <strong>{data.job.name}</strong> and have a free job slot. They keep their active job unless unemployed. Other jobs in this department stay on file.</p>
            {#if data.defaultRole}
                <p class="text-sm text-muted wrap-anywhere">With this job selected, the recruit gets the <strong>{data.defaultRole}</strong> MDT role automatically. Assign extra roles separately.</p>
            {:else if data.defaultRole === false}
                <p class="text-sm text-muted">This department has no default MDT role. Assign any required roles separately after hiring.</p>
            {:else if data.roleBased !== false}
                <p class="text-sm text-muted">Only a configured default role applies automatically. Assign extra MDT roles separately.</p>
            {/if}
        {:else if dismissing}
            <p class="text-sm text-muted">This removes {person.name} from {data.job.label} and ends MDT access through this job. Other jobs and their roles, training records and certifications remain.</p>
        {:else if data.can.grade && choices.length}
            <Select label="New job grade" options={choices} placeholder="Choose a grade" bind:value={grade} disabled={saving || !!error} />
            {#if data.roleBased === false}
                <p class="text-sm text-muted">This department still links MDT access to job grades. Check the officer’s roles after the change.</p>
            {:else}
                <p class="text-sm text-muted">The new Qbox grade can change pay and job duties. MDT roles and unit ranks stay the same.</p>
            {/if}
        {/if}
        {#if hiring || dismissing || (data.can.grade && choices.length)}
            <Field label={hiring ? 'Reason for hire' : dismissing ? 'Reason for dismissal' : 'Reason for grade change'}>
                <textarea rows="3" maxlength="500" bind:value={reason} disabled={saving || !!error} placeholder="Enter at least 3 characters"></textarea>
            </Field>
        {/if}
        {#if dismissing}
            <label class="flex items-start gap-2 text-sm">
                <input type="checkbox" bind:checked={confirmed} disabled={saving} />
                <span>I confirm the dismissal of <strong>{person.name}</strong> from {data.job.label}.</span>
            </label>
        {:else if !hiring}
            {#if person.manualRoles?.length}
                <div class="notice">
                    <p class="text-sm text-muted">These individual MDT assignments must be removed before dismissal.</p>
                    {#each person.manualRoles as role (role.id)}
                        <p class="text-sm wrap-anywhere">{role.name} · {role.jobs?.length ? role.jobs.join(', ') : 'No job restriction'}</p>
                    {/each}
                    {#if person.manualRoles.some(role => role.jobs?.length > 1)}
                        <p class="text-sm text-muted">Remove each shared assignment for {data.job.label} only to keep access through other jobs.</p>
                    {/if}
                    {#if person.manualRoles.some(role => !role.jobs)}
                        <p class="text-sm text-muted">Unrestricted roles apply across the department. Check all jobs before removing them.</p>
                    {/if}
                    {#if onroles}
                        <button class="mt-1 text-sm text-accent-light" disabled={saving} onclick={onroles}>Review roles</button>
                    {:else}
                        <p class="mt-1 text-sm text-muted">Ask a department manager who can assign these roles to remove them in Management.</p>
                    {/if}
                </div>
            {:else if data.can.fire}
                <div class="notice">
                    <button class="text-sm font-semibold text-danger" disabled={saving || !!error} onclick={() => { reset(); dismissing = true }}>Dismiss officer</button>
                </div>
            {:else if !data.can.grade || !choices.length}
                <p class="text-sm text-muted">No employment changes are available for this officer.</p>
            {/if}
        {/if}
    {/if}
    {#if saving && hiring}
        <p role="status" class="text-sm text-muted">Waiting for {candidate.name} to respond…</p>
    {:else if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
    {/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={saving} onclick={close}>Cancel</Button>
        {#if error}
            <Button variant="subtle" onclick={load}>{hiring ? 'Refresh candidates' : 'Reload employment'}</Button>
        {:else if person && (hiring || dismissing || (data?.can.grade && choices.length))}
            <Button variant={dismissing || demoting ? 'danger' : 'filled'} disabled={!canSubmit} onclick={submit}>
                {saving ? (hiring ? 'Offer sent…' : 'Saving…') : hiring ? 'Send offer' : dismissing ? 'Confirm dismissal'
                    : !next ? 'Save grade' : demoting ? 'Demote officer' : 'Promote officer'}
            </Button>
        {/if}
    {/snippet}
</Modal>

<style>
    .grade, .notice { border-top: 1px solid var(--line); padding-top: 12px; }
    .grade { display: flex; flex-wrap: wrap; justify-content: space-between; gap: 8px; font-size: 14px; }
    textarea { min-height: 74px; padding: 10px 12px; resize: vertical; font-size: 14px; }
    input[type='checkbox'] { flex: none; width: 16px; height: 16px; margin-top: 2px; accent-color: var(--tone-red); }
</style>
