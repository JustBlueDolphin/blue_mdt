<script>
    // Create a report, case or evidence entry, then open it. Evidence can be linked to a report or case at once.
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { open } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Location from './Location.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { evidenceKindOptions, fromLocalInput, kindOptions, PRIORITY, recordError, statusOptions } from './common.js'

    let { type, link = null, subject = null, onclose, oncreated = null } = $props()

    const SETUP = {
        report: { title: 'New report', call: 'records.reports.create', page: 'report', perm: 'reports' },
        case: { title: 'New case', call: 'records.cases.create', page: 'case', perm: 'cases' },
        evidence: { title: 'Log evidence', call: 'records.evidence.create', page: 'evidence_item', perm: 'evidence' },
    }
    const setup = $derived(SETUP[type])

    let title = $state(untrack(() => subject?.type === 'vehicle' ? 'Traffic stop, ' + subject.plate : ''))
    let role = $state(null)
    const needsRole = $derived(subject?.type === 'person' && !role)
    // The modal is opened for one type; its default kind is fixed when it mounts.
    let kind = $state(untrack(() => (type === 'evidence' ? 'other' : subject?.type === 'vehicle' ? 'traffic' : 'incident')))
    let priority = $state('normal')
    let location = $state('')
    let serial = $state('')
    let when = $state('')
    let visibility = $state('internal')
    let locker = $state(null)
    let lockers = $state([])
    let saving = $state(false)
    let error = $state(null)

    const visibilityOptions = $derived([
        { value: 'internal', label: 'Internal (department and sharing)' },
        { value: 'restricted', label: 'Restricted (set who after creating)' },
        ...(can(`${setup.perm}.seal`) ? [{ value: 'sealed', label: 'Sealed' }] : []),
    ])

    $effect(() => {
        if (type !== 'evidence') return
        call('records.lockers.list', {}).then((result) => (lockers = result.rows ?? [])).catch(() => (lockers = []))
    })

    async function copyLast() {
        saving = true
        error = null
        try {
            const last = await call('records.reports.last')
            if (!title.trim()) title = last.title
            if (!location.trim()) location = last.location
            if (kind === 'incident') kind = last.kind
        } catch (err) {
            error = err.code === 'not_found' ? 'No previous report with reusable details.' : errorText(err)
        } finally { saving = false }
    }

    async function create() {
        if (saving || needsRole) return
        if (!title.trim()) return void (error = recordError({ code: 'bad_title' }))
        saving = true
        error = null
        const generation = session.generation
        const data = { title, visibility }
        if (subject) data.subject = { type: subject.type, id: subject.id, role }
        if (type === 'report') Object.assign(data, { kind, location, occurred: fromLocalInput(when) })
        if (type === 'case') data.priority = priority
        if (type === 'evidence') Object.assign(data, { kind, serial, location, collected: fromLocalInput(when), ...(locker ? { locker } : {}), ...(link ? { link } : {}) })
        try {
            const { id } = await call(setup.call, data)
            if (generation !== session.generation) return
            oncreated?.(id)
            onclose()
            if (open(setup.page, { id })) toast('Created', 'success')
            else if (can(setup.perm + '.view')) toast(`Saved. Find it in ${type === 'evidence' ? 'Evidence' : type === 'case' ? 'Cases' : 'Reports'}.`)
            else toast('Saved. You need read access to open this record.')
        } catch (err) {
            error = recordError(err) ?? errorText(err)
        } finally {
            saving = false
        }
    }
</script>

<Modal title={setup.title} width={560} onclose={() => saving || onclose()}>
    {#if type === 'report' && can('reports.view')}
        <Button variant="subtle" disabled={saving} onclick={copyLast}>Copy last title, type and location</Button>
    {/if}
    {#if subject}
        <div class="flex flex-wrap items-center gap-2"><RefChip type={subject.type} id={subject.id} /></div>
        {#if subject.type === 'person'}
            <Select label="Role in report" bind:value={role} disabled={saving} placeholder="Choose a role" options={[
                { value: 'witness', label: 'Witness' }, { value: 'victim', label: 'Victim' }, { value: 'suspect', label: 'Suspect' }
            ]} />
        {/if}
    {/if}
    <TextField label="Title" bind:value={title} disabled={saving} maxlength={160} placeholder={type === 'evidence' ? 'Black pistol, serial filed off' : 'What happened, where'} onenter={create} />
    {#if type === 'report'}
        <div class="grid grid-cols-2 gap-3">
            <Select label="Type" bind:value={kind} options={kindOptions} disabled={saving} />
            <TextField label="Occurred" type="datetime-local" bind:value={when} disabled={saving} />
        </div>
        <Location bind:value={location} disabled={saving} />
    {:else if type === 'case'}
        <Select label="Priority" bind:value={priority} options={statusOptions(PRIORITY)} disabled={saving} />
    {:else}
        <div class="grid grid-cols-2 gap-3">
            <Select label="Type" bind:value={kind} options={evidenceKindOptions} disabled={saving} />
            <TextField label="Serial" bind:value={serial} disabled={saving} maxlength={64} placeholder="If it has one" />
        </div>
        <div class="grid grid-cols-2 gap-3">
            <TextField label="Found at" bind:value={location} disabled={saving} maxlength={160} />
            <TextField label="Collected" type="datetime-local" bind:value={when} disabled={saving} hint="Leave empty for now" />
        </div>
        <Select label="First held by" bind:value={locker} disabled={saving} placeholder="Me" options={lockers.map((l) => ({ value: l.id, label: l.department ? `${l.name} (${l.department.short})` : l.name }))} />
    {/if}
    <Select label="Visibility" bind:value={visibility} options={visibilityOptions} disabled={saving} />
    {#if type === 'report'}
        <p class="text-sm text-muted">Staff with access can read the draft as soon as you create it.</p>
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={saving} onclick={onclose}>Cancel</Button>
        <Button disabled={saving || needsRole} onclick={create}>{type === 'report' ? 'Create draft' : 'Create'}</Button>
    {/snippet}
</Modal>
