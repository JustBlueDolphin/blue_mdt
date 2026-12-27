<script>
    // The server filters visible entries and flags searches that reach its scan limit.
    // Older responses may still include entries with restricted record details.
    import { Button } from '$kit'
    import { dateTime } from '$lib/format.js'
    import { router } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Field from '$lib/components/Field.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { mcall } from './api.js'

    let { overview, version = 0 } = $props()

    const blank = () => ({ actor: '', action: '', recordType: null, recordId: '', from: '', to: '' })
    const actionList = $props.id()
    let filter = $state(blank())
    let applied = $state(blank())
    let table = $state()
    let open = $state(null)
    let capped = $state(false)

    const ACTIONS = [
        { value: 'management.', label: 'Management changes' },
        { value: 'management.permissions', label: 'Permissions' },
        { value: 'management.members.', label: 'Individual roles' },
        { value: 'pd.hire', label: 'Hires' },
        { value: 'pd.grade', label: 'Rank changes' },
        { value: 'pd.fire', label: 'Dismissals' },
        { value: 'pd.pay', label: 'Rank titles and pay' },
        { value: 'management.sharing', label: 'Sharing' },
        { value: 'management.tag.', label: 'Tags' },
        { value: 'record.', label: 'Record changes' },
        { value: 'bulletins.', label: 'Bulletins' },
        { value: 'sops.', label: 'SOPs' },
    ]

    const types = $derived(session.recordTypes.map((t) => ({ value: t.name, label: t.label })))
    const deptOf = (id) => overview.departments.find((d) => d.id === id) ?? (id ? { short: `#${id}` } : null)
    const typeLabel = (name) => types.find((t) => t.value === name)?.label ?? name
    const resultStatus = (value) => value ? { label: 'Allowed', tone: 'green' } : { label: 'Denied', tone: 'red' }
    const actionLabels = {
        'pd.hire': 'Hire officer',
        'pd.grade': 'Change officer rank',
        'pd.fire': 'Dismiss officer',
        'pd.pay': 'Change rank title or pay',
        'management.department.create': 'Create department',
        'management.department.edit': 'Edit department',
        'management.department.delete': 'Delete department',
        'management.department.jobs': 'Change department jobs',
        'management.role.create': 'Create role',
        'management.role.edit': 'Edit role',
        'management.role.delete': 'Delete role',
        'management.role.grades': 'Change job grades',
        'management.members.grant': 'Give role',
        'management.members.revoke': 'Remove role',
        'management.members.save': 'Update individual roles',
        'management.members.unchanged': 'Leave role unchanged',
        'management.permissions': 'Change permissions',
        'management.sharing': 'Change sharing',
        'management.tag.create': 'Create tag',
        'management.tag.edit': 'Edit tag',
        'management.tag.delete': 'Delete tag',
        'record.update': 'Update record',
        'record.view': 'View record',
        'bulletins.create': 'Create bulletin',
    }
    const settings = { grant: 'Allow', deny: 'Deny', inherit: 'Inherit' }
    function jobValue(value) {
        if (value === false) return 'Outside this job'
        if (typeof value === 'number') return 'Grade ' + value
        return value ? value.name + ' · $' + value.payment + ' per paycheck' : 'Unknown'
    }
    const seconds = (value, end) => (value ? Math.floor(new Date(`${value}T${end ? '23:59:59' : '00:00:00'}`).getTime() / 1000) : 0)

    let showFilters = $state(false)
    const columns = $derived(router.dock ? [
        { key: 'actor', label: 'Who', width: '45%' },
        { key: 'action', label: 'Action' },
    ] : [
        { key: 'at', label: 'When', width: '180px' },
        { key: 'actor', label: 'Who', width: '240px' },
        { key: 'action', label: 'Action' },
        { key: 'record', label: 'Record', width: '220px' },
        { key: 'result', label: 'Result', width: '135px' },
    ])

    async function load({ page, perPage }) {
        const result = await mcall('management.audit', {
            page, perPage,
            actor: applied.actor.trim().toUpperCase(), action: applied.action.trim(), recordType: applied.recordType ?? '', recordId: applied.recordId.trim(),
            from: seconds(applied.from, false), to: seconds(applied.to, true),
        })
        capped = result?.capped === true
        return result
    }

    function apply() {
        applied = { ...filter }
        showFilters = false
    }

    function reset() {
        filter = blank()
        applied = blank()
    }

    $effect(() => {
        if (version) table?.reload()
    })
</script>

{#if router.dock}
    <div class="flex shrink-0 items-center gap-2">
        <span class="flex-1 text-sm text-muted">{Object.values(applied).some(Boolean) ? 'Filtered entries' : 'All entries'}</span>
        <Button variant="subtle" size="sm" onclick={() => (showFilters = !showFilters)}>{showFilters ? 'Hide filters' : 'Show filters'}</Button>
    </div>
{/if}
{#if !router.dock || showFilters}
    <div class="flex shrink-0 flex-wrap items-end gap-2">
        <TextField label="Citizen ID" bind:value={filter.actor} maxlength={16} class="w-36" onenter={apply} />
        <Field label="Action" class="min-w-48 flex-1">
            <input class="h-9 px-3 text-sm" list={actionList} bind:value={filter.action} placeholder="Choose or type an action" onkeydown={(e) => e.key === 'Enter' && apply()} />
            <datalist id={actionList}>
                {#each ACTIONS as a (a.value)}<option value={a.value}>{a.label}</option>{/each}
            </datalist>
        </Field>
        <Select label="Record type" bind:value={filter.recordType} options={types} placeholder="Any" class="w-44" />
        <TextField label="Record ID" bind:value={filter.recordId} maxlength={64} class="w-32" onenter={apply} />
        <TextField label="From" type="date" bind:value={filter.from} class="w-40" />
        <TextField label="To" type="date" bind:value={filter.to} class="w-40" />
        <div class="flex gap-2">
            <Button variant="subtle" onclick={reset}>Clear</Button>
            <Button onclick={apply}>Filter</Button>
        </div>
    </div>
    <p class="text-[13px] text-muted">
        The log covers all departments you can audit. End an action with a dot to search a whole group, like “management.”
        {#if !overview.superadmin && filter.recordId && !filter.recordType}Choose a record type to search by ID.{/if}
    </p>
{/if}
{#if capped}
    <p class="notice" style="--tone: var(--tone-amber)">Only the latest 2,000 entries were checked. Narrow your search to see older entries.</p>
{/if}

<DataTable bind:this={table} {columns} {load} key={JSON.stringify(applied)} perPage={50} onrowclick={(row) => (open = row)} empty="No matching audit entries. Try a different date or clear the filters." class="audit-list">
    {#snippet cell(row, column)}
        {#if column.key === 'at'}
            <span class="text-muted">{dateTime(row.at)}</span>
        {:else if column.key === 'actor'}
            <p class="text-[15px] font-semibold wrap-anywhere">{row.name ?? row.citizenid ?? 'System'}</p>
            {#if router.dock}<p class="sub">{dateTime(row.at)}</p>{/if}
            <p class="sub">
                {#if row.name && row.citizenid}<span>{row.citizenid}</span>{/if}
                <Dept of={deptOf(row.department)} />
            </p>
        {:else if column.key === 'action'}
            <p class="font-semibold wrap-anywhere">{actionLabels[row.action] ?? row.action}</p>
            <p class="sub wrap-anywhere">
                {#if router.dock}
                    {#if row.result != null}<Badge status={resultStatus(row.result)} />{/if}
                    {#if row.restricted}<span>Restricted</span>{:else if row.recordType}<span>{typeLabel(row.recordType)} {row.recordId ?? ''}</span>{/if}
                {/if}
                {#if !router.dock && actionLabels[row.action]}<span>{row.action}</span>{/if}
                {#if row.permission}<span>{row.permission}</span>{/if}
            </p>
        {:else if column.key === 'record'}
            {#if row.restricted}
                <span class="text-dim">{row.recordType ? `${typeLabel(row.recordType)} (restricted)` : 'Restricted'}</span>
            {:else if row.recordType}
                <p>{typeLabel(row.recordType)}</p>
                {#if row.recordId}<p class="sub wrap-anywhere">{row.recordId}</p>{/if}
            {:else}
                <span class="text-dim">None</span>
            {/if}
        {:else if column.key === 'result'}
            {#if row.result != null}<Badge status={resultStatus(row.result)} />{:else}<span class="text-dim">Not recorded</span>{/if}
        {/if}
    {/snippet}
</DataTable>

{#if open}
    <Modal title="Audit entry #{open.id}" width={640} onclose={() => (open = null)}>
        <dl class="values">
            <div>
                <dt>Who</dt><dd>{open.name ?? open.citizenid ?? 'System'}</dd>
                {#if open.name && open.citizenid}<p class="sub">{open.citizenid}</p>{/if}
            </div>
            <div><dt>When</dt><dd>{dateTime(open.at)}</dd></div>
            <div><dt>Department</dt><dd>{#if open.department}<Dept of={deptOf(open.department)} />{:else}None{/if}</dd></div>
            <div><dt>Result</dt><dd>{#if open.result != null}<Badge status={resultStatus(open.result)} />{:else}Not recorded{/if}</dd></div>
            <div>
                <dt>Action</dt><dd>{actionLabels[open.action] ?? open.action}</dd>
                {#if actionLabels[open.action]}<p class="sub wrap-anywhere">{open.action}</p>{/if}
            </div>
            <div><dt>Record</dt><dd>{open.restricted ? 'Restricted' : open.recordType ? `${typeLabel(open.recordType)} ${open.recordId ?? ''}` : 'None'}</dd></div>
            {#if open.permission}<div><dt>Permission</dt><dd>{open.permission}</dd></div>{/if}
        </dl>
        {#if open.restricted}
            <p class="text-sm text-dim">You don’t have access to this record’s details.</p>
        {:else if ['pd.hire', 'pd.grade', 'pd.fire', 'pd.pay'].includes(open.action) && open.details?.job}
            <dl class="values">
                <div><dt>Job</dt><dd>{open.details.job}</dd></div>
                {#if open.details.citizenid}<div><dt>Officer</dt><dd>{open.details.citizenid}</dd></div>
                {:else}<div><dt>Grade</dt><dd>{open.details.level}</dd></div>{/if}
                <div><dt>Before</dt><dd>{jobValue(open.details.before)}</dd></div>
                <div><dt>After</dt><dd>{jobValue(open.details.after)}</dd></div>
            </dl>
            <p class="label">Reason</p><p class="text-sm whitespace-pre-wrap wrap-anywhere">{open.details.reason}</p>
        {:else if open.action === 'management.members.save' && Array.isArray(open.details?.changes)}
            <h3 class="label">Individual roles for {open.details.citizenid}</h3>
            {#each open.details.changes as change}
                <div class="row text-sm">
                    <span class="flex-1 font-semibold wrap-anywhere">{change.roleName}</span>
                    <span class="text-muted">{change.enabled ? 'Assigned' : 'Removed'}</span>
                </div>
            {/each}
        {:else if open.action === 'management.permissions' && Array.isArray(open.details?.changes)}
            <h3 class="label">Permission changes</h3>
            {#each open.details.changes as change}
                <div class="row flex-wrap text-sm">
                    <div class="min-w-0 flex-1 wrap-anywhere">
                        <p class="font-semibold">{change.roleName} (#{change.role})</p>
                        <p class="sub">{change.permission}</p>
                    </div>
                    <div><p class="text-[13px] text-dim">Before</p>{settings[change.from] ?? change.from}</div>
                    <div><p class="text-[13px] text-dim">After</p>{settings[change.to] ?? change.to}</div>
                </div>
            {/each}
        {:else if open.details != null}
            <h3 class="label">Details</h3>
            <pre class="text-[13px] whitespace-pre-wrap text-muted wrap-anywhere">{JSON.stringify(open.details, null, 2)}</pre>
        {:else}
            <p class="text-sm text-dim">No additional details.</p>
        {/if}
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (open = null)}>Close</Button>
        {/snippet}
    </Modal>
{/if}

<style>
    :global(.narrow .audit-list) { min-height: 320px; }
    :global(.narrow .audit-list table) { min-width: 0; table-layout: fixed; }
</style>
