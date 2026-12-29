<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, onPush, errorText } from '$lib/api.js'
    import { dateTime } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { beforeClose, consumeIntent } from '$lib/router.svelte.js'
    import { session, can } from '$lib/session.svelte.js'
    import { toast, confirm } from '$lib/ui.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Apply from './Apply.svelte'
    import Builder from './Builder.svelte'
    import Response from './Response.svelte'
    import { array, states, reasons } from './common.js'

    let { tab, narrow = false } = $props()
    const home = $derived(session.mode === 'mdt' && session.me?.departments?.find(d => d.primary && d.active && d.onDutyJob))
    const department = $derived(home?.id)
    const manage = $derived(department && (can('applications.edit') || can('applications.responses')))
    const account = $derived(session.mode === 'public' ? 'public:' + session.generation :
        [session.me?.citizenid, department, home?.type, can('applications.view'), can('applications.create'),
            can('applications.edit'), can('applications.responses'), can('applications.review')].join(':'))
    const sections = $derived([{ value: 'available', label: 'Available' }, { value: 'mine', label: 'My applications' },
        ...(manage ? [{ value: 'manage', label: 'Manage forms' }] : [])])
    const statuses = ['submitted', 'reviewing', 'accepted', 'declined'].map(value => ({ value, label: states[value].label }))
    const name = { key: 'title', label: 'Form' }
    const status = { key: 'status', label: 'Status', width: '165px' }
    const updated = { key: 'updatedAt', label: 'Updated', width: '175px' }
    const submitted = { key: 'submittedAt', label: 'Submitted', width: '175px' }
    const columns = {
        available: [name, { key: 'department', label: 'Department', width: '23%' }, { key: 'action', label: 'Your application', width: '185px' }],
        mine: [name, submitted, updated, status],
        manage: [name, status, { key: 'responses', label: 'Responses', width: '175px' }, { key: 'actions', label: 'Manage', align: 'right' }],
        queue: [{ key: 'applicant', label: 'Applicant' }, submitted, updated, status],
    }
    const empty = {
        available: 'No forms are currently open to you.', mine: 'Your submitted applications will appear here.',
        manage: 'There are no forms for you to manage.', queue: 'No applications received yet.',
    }
    let section = $state('available')
    let search = $state('')
    let query = $state('')
    let filter = $state(null)
    let queue = $state(null)
    let setup = $state(null)
    let dialog = $state(null)
    let modal = $state()
    let table = $state()
    let busy = $state(false)
    let revision = 0
    let request = 0
    const refresh = throttledReload(async () => {
        table?.reload()
        const current = dialog
        try {
            if (current?.type === 'response' && current.department) {
                await call('applications.response', { department, form: current.response.form, id: current.response.id, check: true })
            } else if (current?.type === 'edit' && current.setup.form) {
                await call('applications.manage', { department, id: current.setup.form.id, check: true })
            }
        } catch (err) {
            if (dialog !== current) return
            if (['not_found', 'no_access', 'no_permission', 'off_duty', 'session_changed'].includes(err.code)) {
                dialog = null
                toast('This form or application is no longer available to you.', 'error')
            }
        }
    }, 300)
    function select(next, form = null) {
        ++revision
        ++request
        refresh.cancel()
        busy = false
        queue = form && { id: form.id, title: form.title }
        setup = null
        section = next
        filter = null
        search = query = ''
        dialog = null
    }
    function searchFor(value) {
        if (value === search) query = value.trim().slice(0, 80)
    }
    async function load(options) {
        const id = ++request
        const args = { ...options, query }
        let data
        try {
            if (section === 'available') data = await call('applications.list', args)
            else if (section === 'mine') data = await call('applications.mine', options)
            else if (section === 'manage') {
                data = await call('applications.manage', { ...args, department })
                if (id === request) setup = data
            } else {
                data = await call('applications.queue', { ...args, department, form: queue.id, status: filter ?? undefined })
                if (id === request) queue.title = data.title
            }
        } catch (err) {
            if (id === request && (section === 'manage' || section === 'queue')) {
                setup = null
                if (['no_permission', 'not_found', 'session_changed'].includes(err.code)) {
                    select('available')
                    toast(reasons[err.code] ?? errorText(err), 'error')
                }
            }
            throw err
        }
        return { ...data, rows: array(data.rows) }
    }
    async function act(fn) {
        if (busy || dialog) return
        const id = ++revision
        busy = true
        try {
            const next = await fn()
            if (id === revision && next) dialog = next
        } catch (err) {
            if (id === revision) {
                toast(reasons[err.code] ?? errorText(err), 'error')
                if (['stale', 'no_permission', 'not_found'].includes(err.code)) refresh()
            }
        } finally { if (id === revision) busy = false }
    }
    async function receipt(id) {
        return { type: 'response', response: await call('applications.receipt', { id }) }
    }
    function showForm(id) {
        return act(async () => {
            const form = await call('applications.form', { id })
            if (form.receipt && form.status !== 'withdrawn') return receipt(form.receipt)
            return { type: 'apply', form }
        })
    }
    function showQueue(event, row) {
        // The parent table observes the new section synchronously. Keep this
        // form button from becoming a click on a similarly numbered response.
        event.stopPropagation()
        select('queue', row)
    }
    function inspect(row) {
        if (section === 'available') return showForm(row.id)
        if (section === 'mine') return act(() => receipt(row.id))
        if (section === 'queue' && row.form === queue.id) return act(async () => ({ type: 'response', department,
            response: await call('applications.response', { department, form: row.form, id: row.id }) }))
    }
    function edit(id) {
        return act(async () => ({ type: 'edit', setup: id ? await call('applications.manage', { department, id }) : setup }))
    }
    function change(row, state) {
        return act(async () => {
            const target = { id: row.id, version: row.version, department, state }
            const action = {
                open: { title: 'Open form?', body: 'Eligible applicants will be able to see and submit this form.', confirm: 'Open' },
                closed: { title: 'Close form?', body: 'New submissions will stop. You can still review existing applications and reopen the form.', confirm: 'Close form' },
                delete: { title: 'Delete form permanently?', body: 'This deletes the form, all responses, applicant receipts and private notes. This cannot be undone.', confirm: 'Delete permanently', danger: true },
            }[state]
            const id = revision
            if (!await confirm({ ...action, body: '“' + row.title + '”\n' + action.body }) || id !== revision) return
            await call('applications.state', { ...target, confirm: state === 'delete' })
            if (id !== revision) return
            toast(state === 'open' ? 'Form opened' : state === 'closed' ? 'Form closed' : 'Form deleted', 'success')
            refresh.cancel()
            table?.reload(state === 'delete' ? 1 : undefined)
        })
    }
    function close() { dialog = null }
    function saved() {
        const previous = dialog
        close()
        refresh.cancel()
        if (previous?.type === 'apply') select('mine')
        else if (previous?.type === 'edit') {
            search = query = ''
            table?.reload(1)
        } else table?.reload()
    }
    // A different user or privilege set clears private data. Routine changes to
    // unrelated records only recheck access, preserving an active applicant's work.
    $effect(() => {
        account
        return () => select('available')
    })
    $effect(() => {
        session.generation
        untrack(() => { if (dialog) refresh() })
    })
    $effect(() => {
        const link = consumeIntent(tab.key)
        if (link?.form) untrack(() => showForm(Number(link.form)))
    })
    $effect(() => beforeClose(tab.key, async () => {
        if (dialog) await modal?.close()
        return !dialog
    }))
    $effect(() => {
        const stop = onPush('applications.changed', refresh)
        return () => { stop(); refresh.cancel() }
    })
</script>

{#snippet formActions(row)}
    <div class="flex flex-wrap gap-1.5" class:justify-end={!narrow}>
        {#if row.can.edit}
            <Button size="sm" variant="subtle" onclick={() => edit(row.id)}>Edit</Button>
            {#if row.state === 'open'}
                <Button size="sm" variant="subtle" onclick={() => change(row, 'closed')}>Close form</Button>
            {:else}
                <Button size="sm" variant="accent" onclick={() => change(row, 'open')}>Open form</Button>
                {#if row.can.control}<Button size="sm" variant="danger" onclick={() => change(row, 'delete')}>Delete</Button>{/if}
            {/if}
        {:else}<span class="text-[13px] text-muted">{row.can.review ? 'Review only' : 'Read only'}</span>{/if}
    </div>
{/snippet}

{#snippet formResponses(row)}
    {#if row.can.read}
        <Button size="sm" onclick={event => showQueue(event, row)}>Responses ({row.total})</Button>
        {#if row.pending}<p class="mt-1 text-[13px] text-muted">{row.pending} pending</p>{/if}
    {:else}<span class="text-[13px] text-muted">Restricted</span>{/if}
{/snippet}

<div class="page">
    <div class="card head">
        {#if section === 'queue'}
            <Button variant="subtle" onclick={() => select('manage')}>Back to forms</Button>
            <h1 class="min-w-0 truncate" title={queue.title}>{queue.title}</h1>
        {:else}
            <h1>Applications</h1>
            <Chips options={sections} value={section} all={null} onchange={value => { if (value !== section) select(value) }} />
        {/if}
        {#if section === 'manage' || section === 'queue'}<Dept of={home} />{/if}
        <div class="ml-auto flex min-w-0 flex-wrap items-center gap-2">
            {#if busy}<span class="text-sm text-muted" role="status">Working…</span>{/if}
            {#if section !== 'mine'}
                <SearchInput bind:value={search} onsearch={searchFor} class="min-w-36 w-60 max-w-full"
                    placeholder={section === 'queue' ? 'Name or citizen ID' : section === 'manage' ? 'Search by form title' : 'Search forms or departments'} />
            {/if}
            <Button variant="subtle" onclick={() => table?.reload()}>Refresh</Button>
            {#if section === 'manage' && setup?.canCreate}
                <Button variant="accent" onclick={() => edit()}><Icon name="plus" size={16} />New form</Button>
            {/if}
        </div>
    </div>
    {#if section === 'queue'}
        <div class="flex flex-wrap items-center gap-3">
            <h2 class="text-sm font-semibold">Responses</h2>
            <Chips options={statuses} value={filter} onchange={value => filter = value} />
        </div>
    {/if}
    {#key section + ':' + session.generation + ':' + (queue?.id ?? '')}
        <DataTable bind:this={table} columns={narrow && section === 'manage' ? [name] : columns[section]} {load} key={query + ':' + filter}
            empty={query || filter ? 'No results match your filters.' : empty[section]} onrowclick={section === 'manage' ? null : inspect}>
            {#snippet cell(row, column)}
                {#if column.key === 'title'}
                    <p class="font-semibold wrap-anywhere">{row.title}</p>
                    {#if row.description}<p class="mt-0.5 line-clamp-2 text-[13px] text-muted wrap-anywhere">{row.description}</p>{/if}
                    {#if narrow && section === 'manage'}
                        <div class="my-2 flex flex-wrap items-center gap-2">
                            <Badge status={states[row.status ?? row.state]} />
                            {@render formResponses(row)}
                        </div>
                        {@render formActions(row)}
                    {/if}
                    {#if section === 'mine'}<p class="text-[13px] text-muted">Application #{row.id}</p>{/if}
                {:else if column.key === 'department'}
                    <Dept of={row.department} />
                    <p class="text-[13px] text-muted wrap-anywhere">{row.department.name}</p>
                {:else if column.key === 'action'}
                    {#if row.status && row.status !== 'withdrawn'}<Badge status={states[row.status]} />
                    {:else}<span class="text-accent-light">{row.status === 'withdrawn' ? 'Apply again' : 'Apply'}</span>{/if}
                {:else if column.key === 'applicant'}
                    <p class="font-semibold wrap-anywhere">{row.applicant}</p>
                    <p class="text-[13px] text-muted">{row.citizenid}</p>
                {:else if column.key === 'status'}
                    <Badge status={states[row.status ?? row.state]} />
                {:else if column.key === 'actions'}
                    {@render formActions(row)}
                {:else if column.key === 'responses'}
                    {@render formResponses(row)}
                {:else}
                    <span class="whitespace-nowrap text-muted">{dateTime(row[column.key])}</span>
                {/if}
            {/snippet}
        </DataTable>
    {/key}
</div>

{#if dialog?.type === 'apply'}
    <Apply bind:this={modal} form={dialog.form} onclose={close} onsaved={saved} />
{:else if dialog?.type === 'edit'}
    <Builder bind:this={modal} setup={dialog.setup} onclose={close} onsaved={saved} />
{:else if dialog?.type === 'response'}
    <Response bind:this={modal} response={dialog.response} department={dialog.department} onclose={close} onsaved={saved} />
{/if}
