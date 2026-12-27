<script>
    // Department details and the qbx jobs that make people members. Super-admins create and delete departments.
    import { Button } from '$kit'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Field from '$lib/components/Field.svelte'
    import Setting from './Setting.svelte'
    import ColourField from './ColourField.svelte'
    import { confirm } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import ServiceSelect from '$lib/components/ServiceSelect.svelte'
    import { serviceDetails } from '$lib/services.js'
    import TextField from '$lib/components/TextField.svelte'
    import { save } from './api.js'

    let { overview, dept = null } = $props()

    const TYPE_LABELS = { police: 'Police', doj: 'Justice', ems: 'EMS', civil: 'Civil / other', lawyer: 'Lawyers' }
    const types = $derived(overview.types.map((t) => ({ value: t, label: TYPE_LABELS[t] ?? t })))

    const blank = () => ({ name: '', short: '', type: 'police', colour: '#1971c2', logo: '', requireDuty: true })
    const blankNew = () => ({ ...blank(), administrator: '' })
    const fromDept = (d) => ({ name: d.name, short: d.short, type: d.type, colour: d.colour, logo: d.logo ?? '', requireDuty: d.requireDuty })

    let form = $state(blank())
    let jobs = $state([])
    let busy = $state(false)
    let creating = $state(null)
    let newJob = $state(null)
    let preset = $state('')
    const conflict = $derived(creating && overview.departments.find(d =>
        d.short.toUpperCase() === creating.short.trim().toUpperCase()))

    function choosePreset(code) {
        preset = code
        // Only prefill the four public fields. Keep any first administrator and duty choice.
        const { name, short, type, colour } = serviceDetails(code) ?? blank()
        Object.assign(creating, { name, short, type, colour })
    }

    $effect(() => {
        if (!dept) return
        form = fromDept(dept)
        jobs = dept.jobs.map((j) => ({ ...j }))
    })

    const jobInfo = (name) => overview.jobs.find((j) => j.name === name)
    const gradeOptions = (name) => (jobInfo(name)?.grades ?? []).map((g) => ({ value: g.level, label: `${g.name} (${g.level})` }))
    const jobOptions = $derived(overview.jobs.filter((j) => !jobs.some((m) => m.job === j.name)).map((j) => ({ value: j.name, label: `${j.label} (${j.name})` })))
    const dirty = $derived(dept && JSON.stringify(form) !== JSON.stringify(fromDept(dept)))
    const jobsDirty = $derived(dept && JSON.stringify(jobs) !== JSON.stringify(dept.jobs))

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
            await save('management.department.save', { id, ...rest, logo: logo.trim() || false })
        } finally {
            busy = false
        }
    }

    async function saveJobs() {
        busy = true
        await save('management.department.jobs', { id: dept.id, jobs: jobs.map((j) => ({ job: j.job, minGrade: Number(j.minGrade) })) })
        busy = false
    }

    function addJob() {
        if (!newJob) return
        jobs.push({ job: newJob, minGrade: 0 })
        newJob = null
    }

    async function create() {
        if (busy || conflict) return
        busy = true
        const { logo, administrator, ...rest } = creating
        const first = administrator.trim().toUpperCase()
        const done = await save('management.department.save', { ...rest, logo: logo.trim() || false, administrator: first || undefined }, 'Department created')
        busy = false
        if (done) creating = null
    }

    async function remove() {
        const id = dept.id
        const ok = await confirm({ title: `Delete ${dept.short}?`, body: 'This removes its roles, permissions, job assignments and sharing rules. Only empty departments without active pay overrides can be deleted.', confirm: 'Delete', danger: true })
        if (ok && dept?.id === id) await save('management.department.delete', { id }, 'Department deleted')
    }
</script>

{#snippet details(values, editable, canChangeType)}
    <TextField label="Name" bind:value={values.name} maxlength={64} disabled={!editable} />
    <div class="flex gap-3">
        <TextField class="flex-1" label="Short code" bind:value={values.short} maxlength={12} disabled={!editable} />
        <Select class="flex-1" label="Type" bind:value={values.type} options={types} disabled={!canChangeType} />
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
        {#if dept}<Button variant="danger" size="sm" onclick={remove}>Delete department</Button>{/if}
        <Button variant="subtle" size="sm" onclick={() => { preset = ''; creating = blankNew() }}><Icon name="plus" size={15} /> New department</Button>
    </div>
{/snippet}

{#if !dept}
    <p class="text-sm text-dim">Create your first department to set up jobs and roles.</p>
    {#if overview.superadmin}{@render adminActions()}{/if}
{:else}
    <div class="cols">
        <div>
            <Card title="Details">
                {#snippet actions()}
                    {#if dept.can.manage}
                        <Button variant="subtle" size="sm" disabled={!dirty || busy} onclick={() => (form = fromDept(dept))}>Reset</Button>
                        <Button size="sm" disabled={!dirty || busy} onclick={saveDetails}>Save details</Button>
                    {/if}
                {/snippet}
                <div class="part flex flex-col gap-3">{@render details(form, dept.can.manage, overview.superadmin)}</div>
                {#if overview.superadmin}<div class="part">{@render adminActions()}</div>{/if}
            </Card>
        </div>

        <div class="wide">
            <Card title="Jobs" count={jobs.length}>
                {#snippet actions()}
                    {#if dept.can.jobs}
                        <Button variant="subtle" size="sm" disabled={!jobsDirty || busy} onclick={() => (jobs = dept.jobs.map((j) => ({ ...j })))}>Reset</Button>
                        <Button size="sm" disabled={!jobsDirty || busy} onclick={saveJobs}>Save jobs</Button>
                    {/if}
                {/snippet}
                <p class="text-[13px] text-muted">People with these jobs join the department at the minimum grade or above. Choose which roles they get under Roles.</p>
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
                            <Button variant="danger" size="sm" onclick={() => jobs.splice(i, 1)}>Remove</Button>
                        {/if}
                    </div>
                {:else}
                    <p class="text-sm text-dim">No one joins by job yet.{dept.can.jobs ? ' Add a job below.' : ''}</p>
                {/each}
                {#if dept.can.jobs}
                    <div class="flex flex-wrap items-end gap-2">
                        <Select label="New job" bind:value={newJob} options={jobOptions} placeholder="Choose a job" class="max-w-72 min-w-36 flex-1" />
                        <Button variant="subtle" size="sm" disabled={!newJob} onclick={addJob}><Icon name="plus" size={15} /> Add job</Button>
                    </div>
                {/if}
            </Card>
        </div>
    </div>
{/if}

{#if creating}
    <Modal title="New department" width={560} onclose={() => (creating = null)}>
        <Field label="Service template" hint="Fills in the name, short code, type and colour. Link jobs separately after creation.">
            <ServiceSelect label="Service template" value={preset} placeholder="Start blank" types={overview.types} onchange={choosePreset} />
        </Field>
        {@render details(creating, true, true)}
        {#if conflict}
            <p role="alert" class="text-sm text-danger">{conflict.short} belongs to {conflict.name}. Choose another short code.</p>
        {/if}
        <TextField label="First administrator (citizen ID)" bind:value={creating.administrator} maxlength={16} placeholder="Optional" />
        <p class="text-[13px] text-muted">New departments start with two roles, Member and Command. The first administrator gets Command. If you leave this blank, only super-admins can manage the department until someone gets Command.</p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (creating = null)}>Cancel</Button>
            <Button disabled={busy || !!conflict || !creating.name.trim() || !creating.short.trim()} onclick={create}>Create department</Button>
        {/snippet}
    </Modal>
{/if}
