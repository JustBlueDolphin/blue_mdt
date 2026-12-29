<script>
    // Department details and the qbx jobs that make people members. Super-admins create and delete departments.
    import { Button } from '$kit'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Field from '$lib/components/Field.svelte'
    import Setting from './Setting.svelte'
    import ColourField from './ColourField.svelte'
    import { open } from '$lib/router.svelte.js'
    import { getPage } from '$lib/registry.js'
    import { can, session } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import ServiceSelect from '$lib/components/ServiceSelect.svelte'
    import { serviceDetails } from '$lib/services.js'
    import TextField from '$lib/components/TextField.svelte'
    import { administratorSummary, explain, mcall, save } from './api.js'
    import PayGrades from '../pd/PayGrades.svelte'
    import { affectedOverrides } from '../pd/payImpact.js'

    let { overview, dept = null } = $props()

    const TYPE_LABELS = { police: 'Police', doj: 'Justice', ems: 'EMS', civil: 'Civil / other', lawyer: 'Lawyers' }
    const types = $derived(overview.types.map((t) => ({ value: t, label: TYPE_LABELS[t] ?? t })))

    const blank = () => ({ name: '', short: '', type: 'police', colour: '#1971c2', logo: '', requireDuty: true })
    const fromDept = (d) => ({ name: d.name, short: d.short, type: d.type, colour: d.colour, logo: d.logo ?? '', requireDuty: d.requireDuty })
    const base = $derived(dept?.roles.find(role => role.defaultRole))

    let form = $state(blank())
    let jobs = $state([])
    let busy = $state(false)
    let creating = $state(null)
    let administrator = $state(null)
    let newJob = $state(null)
    let jobCatalog = $state([])
    let overrides = $state([])
    let review = $state(null)
    let preset = $state('')
    const conflict = $derived(creating && overview.departments.find(d =>
        d.short.toUpperCase() === creating.short.trim().toUpperCase()))
    const first = $derived(administrator?.trim().toUpperCase())
    const validFirst = $derived(administrator === null || /^[A-Z0-9]{1,50}$/.test(first))
    const canCreate = $derived(overview.superadmin && creating?.name.trim() && creating.short.trim() && !conflict && validFirst)
    const firstAccess = 'This Command assignment stays in effect until removed, even without a department job. ' + administratorSummary

    function choosePreset(code) {
        preset = code
        // Keep the logo and duty choice when switching templates.
        const { name, short, type, colour } = serviceDetails(code) ?? blank()
        Object.assign(creating, { name, short, type, colour })
    }

    $effect(() => {
        if (!dept) return
        form = fromDept(dept)
        jobs = dept.jobs.map((j) => ({ ...j }))
        jobCatalog = overview.jobs
        overrides = overview.payOverrides ?? []
        review = null
    })

    const jobInfo = (name) => jobCatalog.find((j) => j.name === name)
    const gradeOptions = (name) => (jobInfo(name)?.grades ?? []).map((g) => ({ value: g.level, label: `${g.name} (${g.level})` }))
    const jobOptions = $derived(jobCatalog.filter((j) => !jobs.some((m) => m.job === j.name)).map((j) => ({ value: j.name, label: `${j.label} (${j.name})` })))
    const dirty = $derived(dept && JSON.stringify(form) !== JSON.stringify(fromDept(dept)))
    const jobsDirty = $derived(dept && JSON.stringify(jobs) !== JSON.stringify(dept.jobs))
    const jobsValid = $derived(jobs.every(job => Number.isInteger(job.minGrade) && job.minGrade >= 0 && job.minGrade <= 255))
    const typeImpact = $derived(dept?.type === 'police' && form.type !== dept.type
        ? overrides.filter(o => o.department === dept.id) : [])
    const jobImpact = $derived(dept && jobsDirty ? affectedOverrides(overrides, dept, jobs) : [])

    // Refresh the warning and grade titles without discarding pending changes.
    let latest = 0
    async function refreshOverrides() {
        const original = overview
        const request = ++latest
        try {
            const next = await mcall('management.overview')
            if (overview !== original || request !== latest) return
            overrides = next.payOverrides ?? []
            jobCatalog = next.jobs
        } catch (err) { toast(explain(err), 'error') }
    }
    function saveError(err) {
        toast(explain(err), 'error')
        if ((err?.code ?? err) === 'pay_overrides') refreshOverrides()
    }

    async function saveDetails() {
        if (busy || !dept || !dirty) return
        const { id, type } = dept
        const { logo, ...rest } = form
        busy = true
        try {
            if (rest.type !== dept.type) {
                const ok = await confirm({
                    title: `Change the type of ${dept.short}?`,
                    body: 'Training history stays with the current type. Restore it to see that history again. Departments with application forms must keep their type.',
                    confirm: 'Change type',
                })
                if (!ok || dept?.id !== id || dept.type !== type) return
            }
            await save('management.department.save', { id, ...rest, logo: logo.trim() || false }, 'Saved', saveError)
        } finally {
            busy = false
        }
    }

    async function saveJobs() {
        if (busy || !jobsDirty || !jobsValid) return
        busy = true
        try {
            await save('management.department.jobs', { id: dept.id, jobs: jobs.map(({ job, minGrade }) => ({ job, minGrade })) }, 'Saved', saveError)
        } finally { busy = false }
    }

    function addJob() {
        if (!newJob) return
        jobs.push({ job: newJob, minGrade: jobInfo(newJob)?.grades?.[0]?.level ?? 0 })
        newJob = null
    }

    async function create() {
        if (busy || !canCreate) return
        busy = true
        const { logo, ...rest } = creating
        const recipient = first
        try {
            if (recipient && !await confirm({
                title: 'Give ' + recipient + ' Command in ' + rest.short.trim().toUpperCase() + '?',
                body: firstAccess, confirm: 'Create and grant Command', danger: true,
            })) return
            if (!canCreate || first !== recipient) return
            const done = await save('management.department.save', { ...rest, logo: logo.trim() || false,
                administrator: recipient || undefined }, 'Department created')
            if (done) {
                creating = null
                if (done.id) open('management', { department: done.id, section: 'departments' })
            }
        } finally { busy = false }
    }

    async function remove() {
        const id = dept.id
        const ok = await confirm({ title: `Delete ${dept.short}?`, body: 'This removes its roles, permissions, job assignments and sharing rules. Only empty departments without active pay overrides can be deleted.', confirm: 'Delete', danger: true })
        if (ok && dept?.id === id) await save('management.department.delete', { id }, 'Department deleted')
    }
</script>

{#snippet affected(items)}
    {#if items.length}
        {@const mine = items.filter(o => o.department === session.me?.primary && o.job === session.me?.job)}
        <div class="flex flex-col items-start gap-2 text-sm">
            <p class="wrap-anywhere text-muted" role="status">
                Before saving, clear the overrides for <strong>{items.map(o => o.job + ' grade ' + o.level).join(', ')}</strong>
                in PD Command → Ranks and pay.
            </p>
            {#if mine.length && can('pd.pay') && getPage('pd')}
                <Button variant="subtle" size="sm" disabled={busy} onclick={() => review = mine}>Review {mine[0].job} overrides</Button>
            {/if}
        </div>
    {/if}
{/snippet}

{#snippet details(values, editable, canChangeType)}
    <div class="flex flex-wrap gap-3">
        <TextField class="grow basis-64" label="Name" bind:value={values.name} maxlength={64} disabled={!editable} />
        <TextField class="grow basis-28" label="Short code" bind:value={values.short} maxlength={12} disabled={!editable} />
        <Select class="grow basis-36" label="Type" bind:value={values.type} options={types} disabled={!canChangeType} />
        <ColourField bind:value={values.colour} disabled={!editable} />
    </div>
    {#if !canChangeType}<p class="text-[13px] text-dim">Only super-admins can change the department type.</p>{/if}
    <TextField label="Logo URL" bind:value={values.logo} placeholder={editable ? 'https://…' : 'None'} disabled={!editable} />
    {#if editable}
        <Setting label="Limit access to members on duty" checked={values.requireDuty} onchange={(v) => (values.requireDuty = v)} />
    {:else}
        <dl class="values"><div><dt>Access</dt><dd>{values.requireDuty ? 'On duty only' : 'On and off duty'}</dd></div></dl>
    {/if}
{/snippet}

{#snippet adminActions()}
    <div class="flex flex-wrap items-center gap-2">
        {#if dept}<Button variant="danger" size="sm" disabled={busy} onclick={remove}>Delete department</Button>{/if}
        <Button variant="subtle" size="sm" disabled={busy} onclick={() => { preset = ''; administrator = null; creating = blank() }}><Icon name="plus" size={15} /> New department</Button>
    </div>
{/snippet}

{#if !dept}
    <p class="text-sm text-dim">Create your first department to set up jobs and roles.</p>
    {#if overview.superadmin}{@render adminActions()}{/if}
{:else}
    <div class="cols">
        <div class="col-span-full">
            <Card title="Details">
                {#snippet actions()}
                    {#if dept.can.manage}
                        <Button variant="subtle" size="sm" disabled={!dirty || busy} onclick={() => (form = fromDept(dept))}>Reset</Button>
                        <Button size="sm" disabled={!dirty || busy} onclick={saveDetails}>Save details</Button>
                    {/if}
                {/snippet}
                <div class="part flex flex-col gap-3">{@render details(form, dept.can.manage, overview.superadmin)}</div>
                {@render affected(typeImpact)}
                {#if overview.superadmin}<div class="part">{@render adminActions()}</div>{/if}
            </Card>

            <Card title="Department jobs" count={jobs.length}>
                {#snippet actions()}
                    {#if dept.can.jobs}
                        <Button variant="subtle" size="sm" disabled={!jobsDirty || busy} onclick={() => (jobs = dept.jobs.map((j) => ({ ...j })))}>Reset</Button>
                        <Button size="sm" disabled={!jobsDirty || !jobsValid || busy} onclick={saveJobs}>Save jobs</Button>
                    {/if}
                {/snippet}
                <p class="text-[13px] text-muted wrap-anywhere">
                    The minimum grade determines who joins the department.
                    {#if base}Qualifying employees receive <strong>{base.name}</strong> as their base role.
                    {:else}No automatic base role is set.{/if}
                    Assign additional roles by person in Roles. Promotions don’t add extra roles.
                </p>
                {#each jobs as job, i (job.job)}
                    {@const label = `Minimum grade for ${job.job}`}
                    <div class="row flex-wrap items-end">
                        <div class="min-w-20 flex-1">
                            <p class="text-sm font-semibold wrap-anywhere">{jobInfo(job.job)?.label ?? job.job}</p>
                            <p class="sub wrap-anywhere">{job.job}</p>
                        </div>
                        {#if gradeOptions(job.job).length}
                            <Select {label} bind:value={job.minGrade} options={gradeOptions(job.job)} disabled={!dept.can.jobs} class="w-52 max-w-full" />
                        {:else}
                            <Field {label}>
                                <input class="h-9 w-24 px-3 text-sm" type="number" min="0" max="255" bind:value={job.minGrade} disabled={!dept.can.jobs} />
                            </Field>
                        {/if}
                        {#if dept.can.jobs}
                            <Button variant="danger" size="sm" disabled={busy} onclick={() => jobs.splice(i, 1)}>Remove</Button>
                        {/if}
                    </div>
                {:else}
                    <p class="text-sm text-dim">No one joins by job yet.{dept.can.jobs ? ' Add a job below.' : ''}</p>
                {/each}
                {#if dept.can.jobs}
                    {@render affected(jobImpact)}
                    {#if !jobsValid}<p class="text-sm text-danger" role="alert">Minimum grades must be whole numbers from 0 to 255.</p>{/if}
                    <div class="flex flex-wrap items-end gap-2">
                        <Select label="New job" bind:value={newJob} options={jobOptions} placeholder="Choose a job" class="max-w-72 min-w-36 flex-1" />
                        <Button variant="subtle" size="sm" disabled={busy || !newJob} onclick={addJob}><Icon name="plus" size={15} /> Add job</Button>
                    </div>
                {/if}
            </Card>
        </div>
    </div>
{/if}

{#if review && review[0].job === session.me?.job && review[0].department === session.me?.primary && can('pd.pay') && getPage('pd')}
    <PayGrades department={review[0].department} clearLevels={review.map(o => o.level)}
        onclose={() => { review = null; refreshOverrides() }} onsaved={refreshOverrides} />
{/if}

{#if creating}
    <Modal title="New department" width={560} onclose={() => { if (!busy) creating = null }}>
        <Field label="Service template" hint="Fills in the name, short code, type and colour. Link jobs separately after creation.">
            <ServiceSelect label="Service template" value={preset} placeholder="Start blank" types={overview.types} onchange={choosePreset} />
        </Field>
        {@render details(creating, true, true)}
        {#if conflict}
            <p role="alert" class="text-sm text-danger">{conflict.short} belongs to {conflict.name}. Choose another short code.</p>
        {/if}
        <p class="text-[13px] text-muted">Link jobs after creation. Qualifying employees receive the base role automatically. Assign Supervisor and Command individually in Roles.</p>
        <fieldset data-no-draft disabled={busy} class="flex flex-col gap-3">
            <Setting label="Appoint a first administrator" checked={administrator !== null} onchange={checked => administrator = checked ? '' : null} />
            {#if administrator !== null}
                <TextField label="First administrator (citizen ID)" bind:value={administrator} maxlength={50}
                    error={first && !validFirst ? 'Use only letters and numbers.' : null} />
                <p class="notice" style:--tone="var(--tone-amber)">{firstAccess}</p>
            {/if}
        </fieldset>
        {#snippet footer()}
            <Button variant="subtle" disabled={busy} onclick={() => (creating = null)}>Cancel</Button>
            <Button disabled={busy || !canCreate} onclick={create}>Create department</Button>
        {/snippet}
    </Modal>
{/if}
