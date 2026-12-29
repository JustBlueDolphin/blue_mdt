<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { trainingCall, trainingDepartment } from './scope.js'
    const police = $derived(trainingDepartment()?.type === 'police')
    import { date } from '$lib/format.js'
    import { toast } from '$lib/ui.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Field from '$lib/components/Field.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { save } from '../management/api.js'
    import { issueOptions, outcomes, problem, rankError, validity } from './common.js'
    import MemberPicker from './MemberPicker.svelte'
    import RankEditor from './RankEditor.svelte'

    let { department, dialog, onclose, onsaved, checking, checkFailed, retry } = $props()

    // Capture identity and version once. An incoming personnel refresh cannot retarget this form.
    const { kind, item, draft } = untrack(() => dialog)
    const initial = item ?? draft
    const definition = kind === 'catalog'
    const enrolling = kind === 'enrol'
    let member = $state(item?.file?.member)
    const entry = item?.entry
    const awards = kind === 'issue' ? issueOptions(item.catalog, item.file) : []
    const roles = (item?.available ?? []).map(r => ({ value: r.id, label: r.name }))
    const actions = {
        catalog: item ? ['Edit certification', 'Save changes', 'Certification updated'] : ['New certification', 'Create certification', 'Certification created'],
        issue: ['Issue certification', 'Issue certification', 'Certification issued'],
        enrol: ['Add member', 'Add member', 'Member added'],
        rank: ['Change unit rank', 'Change rank', 'Rank updated'],
        renew: ['Renew certification', 'Renew certification', 'Certification renewed'],
        revoke: ['Revoke certification', 'Revoke certification', 'Certification revoked'],
        training: ['Log training', 'Save training', 'Training recorded'],
        complete: ['Complete follow-up', 'Complete follow-up', 'Follow-up completed'],
        grant: ['Assign role', 'Assign role', 'Role assigned'],
        remove: ['Remove role', 'Remove role', 'Individual role removed'],
    }
    const [title, action, success] = actions[kind]
    const required = ['complete', 'training', 'revoke'].includes(kind)
    const roleChange = kind === 'grant' || kind === 'remove'
    const request = Date.now().toString(36) + '-' + Math.random().toString(36).slice(2)
    let name = $state(definition ? initial?.name ?? '' : '')
    let description = $state(definition ? initial?.description ?? '' : '')
    let days = $state(definition ? initial?.days ?? 365 : 0)
    let archived = $state(definition && !!item?.archived)
    let ranked = $state(!!initial?.ranks?.length)
    let titles = $state(initial?.ranks?.length ? [...initial.ranks] : ['Trainee', 'Member', 'Instructor', 'Deputy Lead', 'Unit Lead'])
    let training = $state('')
    let result = $state(null)
    let note = $state('')
    let role = $state(kind === 'remove' ? entry.id : null)
    const scopedJobs = kind === 'remove' ? entry.jobs ?? [] : []
    const currentJob = untrack(() => session.me?.job)
    let revokeJob = $state(scopedJobs.includes(currentJob) ? currentJob : scopedJobs.length === 1 ? scopedJobs[0] : null)
    let certificate = $state(enrolling ? item.id : entry?.certificate ?? (awards.length === 1 ? awards[0].id : null))
    let specialtyRank = $state(kind === 'rank' ? null : 1)
    let busy = $state(false)
    let error = $state('')
    const current = $derived(enrolling ? item : item?.catalog?.find(c => c.id === certificate))
    const prior = $derived(item?.file?.certificates.find(c => c.certificate === certificate))
    const choosingRank = $derived(!!current?.ranks?.length && (kind === 'issue' || enrolling || kind === 'rank'))
    const options = $derived(choosingRank ? current.ranks.slice(0, current.rankLimit)
        .map((title, i) => ({ value: i + 1, label: title }))
        .filter(option => kind !== 'rank' || option.value !== prior.specialtyRank) : [])
    const demoting = $derived(kind === 'rank' && specialtyRank && specialtyRank < prior.specialtyRank)
    const buttonText = $derived(kind === 'rank' && specialtyRank ? (demoting ? 'Demote' : 'Promote') : action)
    const valid = $derived(
        definition ? name.trim() && Number.isInteger(days) && days >= 0 && days <= 3650 && (!ranked || !rankError(titles))
        : !member ? false
        : roleChange ? role && (!scopedJobs.length || scopedJobs.includes(revokeJob))
        : kind === 'training' ? training.trim() && result && note.trim()
        : kind === 'complete' ? note.trim()
        : certificate && current && (!choosingRank || options.some(o => o.value === specialtyRank)) && (!required || note.trim())
    )
    const close = () => { if (!busy) onclose() }

    async function submit() {
        if (busy || checking || checkFailed || !valid) return
        busy = true
        error = ''
        try {
            if (definition) {
                await trainingCall('catalog.save', { department, ...(item ? { id: item.id, version: item.version } : {}),
                    name: name.trim(), description: description.trim(), days, archived,
                    ranks: ranked ? titles.map(t => t.trim()) : [] })
            } else if (roleChange) {
                // PD removes one qualifying job at a time. Only Management has
                // the complete stored scope, including any inactive jobs.
                const removal = scopedJobs.length ? { revokeJob } : { expectedJobs: false }
                const saved = await save(kind === 'grant' ? 'management.members.grant' : 'management.members.revoke',
                    { citizenid: member.citizenid, role, ...(kind === 'remove' && removal) }, null)
                if (!saved) return
            } else {
                const base = { department, citizenid: member.citizenid, note: note.trim() }
                if (kind === 'training') await trainingCall('training', { ...base, title: training.trim(), result, request })
                else if (kind === 'complete') await trainingCall('complete', { ...base, id: entry.id })
                else await trainingCall('certificate', { ...base, certificate, catalogVersion: current.version,
                    version: enrolling ? member.awardVersion : prior?.version ?? 0, action: enrolling ? 'issue' : kind,
                    ...(choosingRank ? { specialtyRank } : {}) })
            }
            toast(revokeJob ? 'Role removed for ' + revokeJob : success, 'success')
            item?.resetPage?.()
            onclose()
            onsaved(member)
        } catch (err) {
            error = problem(err)
            if (['stale', 'not_found', 'invalid_transition', 'archived', 'no_permission'].includes(err?.code)) onsaved()
        } finally {
            busy = false
        }
    }
</script>

<Modal {title} width={definition ? 560 : 510} onclose={close} draftKey={false}>
    {#if enrolling}<h3 class="wrap-anywhere font-semibold">{item.name}</h3>{/if}
    {#if member}
        <div class="flex items-center gap-3">
            <Avatar name={member.name} src={member.photo} size={42} />
            <div class="min-w-0 flex-1">
                <strong class="wrap-anywhere">{member.name}</strong>
                <div class="sub">{#if member.jobTitle}<span>{member.jobTitle}</span>{/if}{#if member.callsign}<span>{member.callsign}</span>{/if}<span>{member.citizenid}</span></div>
            </div>
            {#if enrolling}
                <Button variant="subtle" size="sm" disabled={busy} onclick={() => {
                    member = null
                    specialtyRank = 1
                    note = error = ''
                }}>{police ? 'Change officer' : 'Change member'}</Button>
            {/if}
        </div>
    {/if}
    {#if enrolling && !member}
        <MemberPicker {department} unit={item} choose={officer => member = officer} />
    {:else if definition}
        {#if draft}
            <p class="text-sm text-muted">New for {trainingDepartment()?.short}. Review the suggested requirements and ranks before saving.</p>
        {/if}
        <TextField label="Certification name" bind:value={name} maxlength={96} disabled={busy} />
        <Field label="Requirements (optional)">
            <textarea rows="3" maxlength="500" bind:value={description} disabled={busy} placeholder="Requirements for this certification"></textarea>
        </Field>
        <Field label="Valid for (days)" hint="Enter 0 for no expiry, or 1 to 3,650 days. Existing expiry dates stay the same.">
            <input type="number" min="0" max="3650" step="1" class="h-9 px-3 text-sm" bind:value={days} disabled={busy} />
        </Field>
        <RankEditor bind:titles bind:ranked locked={!!item?.holders} {busy} />
        {#if item}
            <label class="flex items-center gap-2 text-sm"><input type="checkbox" bind:checked={archived} disabled={busy} />Archive certification</label>
            {#if archived}<p class="text-sm text-muted">Existing awards stay on file. New issues and renewals stop until restored.</p>{/if}
        {/if}
    {:else if roleChange}
        {#if kind === 'grant'}
            <Select label="Department role" options={roles} placeholder="Choose a role" bind:value={role} disabled={busy} />
            <p class="text-sm text-muted">This changes MDT permissions and leaves the member’s job grade and unit ranks unchanged.
                {#if item.file.roleBased}The role applies to their current qualifying jobs in this department.{/if}
            </p>
        {:else}
            <p class="wrap-anywhere text-sm">Remove the individual <strong>{entry.name}</strong> role from {member.name}?</p>
            {#if scopedJobs.length}
                {#if scopedJobs.length > 1}
                    <Select label="Remove assignment from" placeholder="Choose a job" options={scopedJobs.map(job => ({ value: job, label: job }))}
                        bind:value={revokeJob} disabled={busy} />
                {/if}
                {#if revokeJob}<p class="wrap-anywhere text-sm text-muted">Only the assignment for <strong>{revokeJob}</strong> will be removed. Other jobs keep their access.</p>{/if}
            {:else}
                <p class="text-sm text-muted">This assignment applies across the department, even without a qualifying job.</p>
            {/if}
            {#if entry.grade}<p class="text-sm text-muted">They will still receive this role automatically while eligible.</p>{/if}
        {/if}
    {:else}
        {#if kind === 'training'}
            <TextField label="Training title" maxlength={120} bind:value={training} disabled={busy} />
            <Select label="Outcome" options={outcomes} placeholder="Choose an outcome" bind:value={result} disabled={busy} />
        {:else if kind === 'complete'}
            <div class="text-sm"><strong class="wrap-anywhere">{entry.title}</strong><div class="sub">Requested by {entry.by} · {date(entry.at)}</div></div>
            <p class="wrap-anywhere whitespace-pre-wrap text-sm text-muted">{entry.note}</p>
        {:else}
            {#if kind === 'issue'}
                <Select label="Certification" options={awards.map(c => ({ value: c.id, label: c.name }))} placeholder="Choose a certification"
                    bind:value={certificate} onchange={() => specialtyRank = 1} disabled={busy} />
            {:else if !enrolling}
                <strong class="wrap-anywhere text-sm">{entry.name}</strong>
                {#if entry.specialtyTitle}<p class="wrap-anywhere text-sm text-muted">Current rank · {entry.specialtyTitle}</p>{/if}
            {/if}
            {#if choosingRank}
                <Select label={kind === 'rank' ? 'New unit rank' : 'Unit rank'} {options}
                    placeholder={kind === 'rank' ? 'Choose a rank' : null} bind:value={specialtyRank} disabled={busy} />
                {#if specialtyRank === current.ranks.length}
                    <p class="text-sm text-muted">This appoints {member.name} to lead {current.name}. They need certification permission to manage lower ranks.</p>
                {/if}
            {/if}
            {#if kind === 'revoke'}
                <p class="text-sm text-muted">This takes effect immediately. The award and reason stay in the member’s history.</p>
            {:else if kind === 'rank'}
                <p class="text-sm text-muted">The member keeps their job grade and {entry.expiresAt ? 'the current expiry on ' + date(entry.expiresAt) : 'permanent certification'}.</p>
            {:else if current}
                <div class="text-sm text-muted">
                    <p>{validity(current.days)}{#if current.days && kind === 'renew' && entry.status === 'due'}{' '}from the current expiry on {date(entry.expiresAt)}{/if}</p>
                    {#if current.description}<p class="wrap-anywhere mt-1 whitespace-pre-wrap">{current.description}</p>{/if}
                </div>
            {/if}
        {/if}
        <Field label={kind === 'revoke' ? 'Reason for revocation' : kind === 'complete' ? 'Completion notes' : required ? 'Training notes' : 'Notes (optional)'}>
            <textarea rows="4" maxlength="1000" bind:value={note} disabled={busy}></textarea>
        </Field>
        <p class="text-[13px] text-muted">The member and authorised training staff can read this entry.</p>
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#if checkFailed && !checking}
        <p role="alert" class="text-sm text-danger">Could not verify access. Your notes are still here. Check access again to save.</p>
    {/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={close}>Cancel</Button>
        {#if checkFailed}
            <Button disabled={busy || checking} onclick={retry}>{checking ? 'Checking…' : 'Check access again'}</Button>
        {:else if !enrolling || member}
            <Button variant={kind === 'revoke' || kind === 'remove' || demoting ? 'danger' : 'filled'} disabled={busy || checking || !valid} onclick={submit}>
                {busy ? 'Saving…' : buttonText}
            </Button>
        {/if}
    {/snippet}
</Modal>

<style>
    textarea { resize: vertical; padding: 10px 12px; font-size: 14px; min-height: 78px; }
</style>
