<script>
    // Bills: drafts, reviews, votes and their outcome. New laws start here; amendments start on the law page.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { throttledReload } from '$lib/reload.js'
    import { call, onPush } from '$lib/api.js'
    import { ago, dateTime } from '$lib/format.js'
    import { open, router } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import DataTable from '$lib/components/DataTable.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import { BILL_STATUS, KINDS, fail, voterRoles } from './util.js'

    let query = $state('')
    let status = $state('open')
    let table = $state()
    let creating = $state(null)
    let process = $state(null)
    let busy = $state(false)

    const FILTERS = [{ value: 'open', label: 'Open' }, { value: '', label: 'All' }, ...Object.entries(BILL_STATUS).map(([value, s]) => ({ value, label: s.label }))]

    const columns = $derived(router.dock ? [
        { key: 'title', label: 'Bill' },
        { key: 'status', label: 'Status', width: '130px' },
    ] : [
        { key: 'title', label: 'Bill' },
        { key: 'kind', label: 'Type', width: '165px' },
        { key: 'status', label: 'Status', width: '150px' },
        { key: 'author', label: 'Drafted by', width: '190px' },
        { key: 'updatedAt', label: 'Changed', width: '140px' },
    ])

    const load = ({ page, perPage }) => call('legislation.bills', { page, perPage, query, status })

    $effect(() => {
        const reload = throttledReload(() => table?.reload())
        const off = onPush('legislation.changed', reload)
        return () => { off(); reload.cancel() }
    })

    async function create() {
        if (busy || !creating?.title.trim()) return
        busy = true
        try {
            const { id } = await call('legislation.createBill', { kind: 'new', title: creating.title })
            creating = null
            open('bill', { id })
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }

    const roles = $derived(voterRoles(session.departments))
    const canManageProcess = $derived(
        can('legislation.manage') && (session.me?.superadmin || session.me?.departments?.some((d) => d.active && d.type === 'doj')),
    )

    async function openProcess() {
        try {
            process = { ...(await call('legislation.settings')) }
        } catch (err) {
            fail(err)
        }
    }

    async function saveProcess() {
        busy = true
        try {
            await call('legislation.saveSettings', { settings: { ...process, quorum: Number(process.quorum), majority: Number(process.majority), voteHours: Number(process.voteHours) } })
            toast('Bill process saved', 'success')
            process = null
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Bills</h1>
        <SearchInput bind:value={query} placeholder="Title or bill number" class="w-72 max-w-full" delay={200} onsearch={() => table?.reload(1)} />
        <div class="flex flex-wrap gap-2">
            {#if canManageProcess}<Button variant="subtle" onclick={openProcess}>Bill settings</Button>{/if}
            {#if can('bills.create')}<Button onclick={() => (creating = { title: '' })}><Icon name="plus" size={16} /> New bill</Button>{/if}
        </div>
        <div class="flex w-full flex-wrap gap-3">
            <Chips options={FILTERS} all={null} value={status} onchange={(v) => (status = v)} />
        </div>
    </header>

    <DataTable bind:this={table} {columns} {load} key={status} class="[&_table]:min-w-0!" onrowclick={(row) => open('bill', { id: row.id })}
        empty={query || status ? 'No bills match. Try another title, number or status.' : 'No bills have been drafted.'}>
        {#snippet cell(row, column)}
            {#if column.key === 'title'}
                <p class="text-[15px] font-semibold wrap-anywhere">{row.title}</p>
                <p class="sub">
                    <span>{row.id}</span>
                    {#if router.dock}
                        <span>{KINDS[row.kind] ?? row.kind}</span>
                        <span>{row.author ?? 'Unknown author'}</span>
                        <span>Changed {ago(row.updatedAt)}</span>
                    {/if}
                    {#if row.status === 'vote' && row.deadline}<span>Vote closes {dateTime(row.deadline)}</span>{/if}
                </p>
            {:else if column.key === 'kind'}
                <span class="text-muted">{KINDS[row.kind] ?? row.kind}</span>
            {:else if column.key === 'status'}
                <Badge status={BILL_STATUS[row.status] ?? { label: row.status, tone: 'grey' }} />
            {:else if column.key === 'author'}
                {row.author ?? 'Unknown'}
            {:else if column.key === 'updatedAt'}
                <span class="text-muted">{ago(row.updatedAt)}</span>
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if creating}
    <Modal title="New bill" onclose={() => (creating = null)}>
        <TextField label="Title" bind:value={creating.title} maxlength={160} placeholder="Firearms Licensing Act" onenter={create} />
        <p class="text-sm text-muted">To amend or repeal an existing law, open it under Laws.</p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (creating = null)}>Cancel</Button>
            <Button disabled={busy || !creating.title.trim()} onclick={create}>Create bill</Button>
        {/snippet}
    </Modal>
{/if}

{#if process}
    <Modal title="Bill settings" onclose={() => (process = null)}>
        <label class="label flex items-center justify-between gap-2">Require review before voting <Toggle checked={process.review} onchange={(v) => (process.review = v)} /></label>
        <Select label="Default voter role" bind:value={process.voterRole} placeholder="Choose voters for each bill" options={roles} />
        {#if session.departments.some((d) => d.roleBased && d.type === 'doj')}
            <p class="text-[13px] text-muted">Without a Justice role selected, City Hall bills go to Justice members with voting rights.</p>
        {/if}
        <div class="grid grid-cols-3 gap-3">
            <TextField label="Quorum %" type="number" bind:value={process.quorum} />
            <TextField label="Majority above %" type="number" bind:value={process.majority} />
            <TextField label="Vote hours" type="number" bind:value={process.voteHours} />
        </div>
        <p class="text-[13px] text-muted">New bills use these defaults. Quorum is the share of voters who must vote. Yes votes must exceed the majority threshold among yes and no votes. Abstentions count only towards quorum.</p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (process = null)}>Cancel</Button>
            <Button disabled={busy} onclick={saveProcess}>Save changes</Button>
        {/snippet}
    </Modal>
{/if}
