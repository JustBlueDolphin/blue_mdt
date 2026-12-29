<script>
    // Standard operating procedures. "To acknowledge" lists released versions the viewer has not acknowledged.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, onPush } from '$lib/api.js'
    import { ago } from '$lib/format.js'
    import { throttledReload } from '$lib/reload.js'
    import { open, router } from '$lib/router.svelte.js'
    import { department, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import DataTable from '$lib/components/DataTable.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { explain, labelOf, loadSopMeta } from './common.js'

    let meta = $state(null)
    let category = $state('')
    let query = $state('')
    let pending = $state(false)
    let table = $state()
    let creating = $state(null)
    let busy = $state(false)

    const columns = $derived([
        { key: 'title', label: 'Procedure' },
        ...(router.dock ? [] : [
            { key: 'category', label: 'Category', width: '180px' },
            { key: 'version', label: 'Version', width: '160px' },
        ]),
        { key: 'status', label: 'Acknowledgement', width: '190px' },
    ])

    const load = ({ page, perPage }) => call('bulletins.sops.list', { page, perPage, category, query, pending })

    $effect(() => {
        loadSopMeta(true).then((m) => (meta = m)).catch(() => {})
    })

    $effect(() => {
        const reload = throttledReload(() => table?.reload(), 1000)
        const offs = [onPush('bulletins.sopsChanged', reload), onPush('bulletins.sopsAcked', reload), onPush('policy.changed', reload)]
        return () => {
            offs.forEach((off) => off())
            reload.cancel()
        }
    })

    const homes = $derived((meta?.create.sops ?? []).map((id) => ({ value: id, label: department(id)?.short ?? `#${id}` })))

    function startNew() {
        const home = meta.create.sops.includes(session.me?.primary) ? session.me.primary : meta.create.sops[0]
        creating = { title: '', code: '', category: 'general', requireAck: true, department: home }
    }

    async function create() {
        if (busy || !creating.title.trim()) return
        busy = true
        try {
            const { id } = await call('bulletins.sops.create', { ...creating, title: creating.title.trim(), code: creating.code.trim() })
            creating = null
            toast('SOP started. Write the draft, then release it.', 'success')
            open('sop', { id })
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }
</script>

<div class="page">
    <header class="card head">
        <h1 class="flex-1">SOPs</h1>
        <label class="label flex items-center gap-2">To acknowledge <Toggle checked={pending} onchange={(v) => (pending = v)} /></label>
        <label>
            <span class="sr-only">Search procedures</span>
            <SearchInput bind:value={query} placeholder="Title or code" class="w-72" delay={200} onsearch={() => table?.reload(1)} />
        </label>
        {#if meta?.create.sops.length}<Button onclick={startNew}><Icon name="plus" size={16} /> New SOP</Button>{/if}
        {#if meta}
            <div class="flex w-full">
                <Chips options={meta.sopCategories} value={category || null} onchange={(v) => (category = v ?? '')} />
            </div>
        {/if}
    </header>

    <DataTable bind:this={table} {columns} {load} key={`${category}:${pending}`} onrowclick={(row) => open('sop', { id: row.id })}
        empty={query || category ? 'No matching procedures. Try another title, code or category.' : pending ? 'You have no procedures left to acknowledge.' : 'No procedures yet.'}>
        {#snippet cell(row, column)}
            {#if column.key === 'title'}
                <p class="flex flex-wrap items-center gap-2 text-[15px] font-semibold wrap-anywhere">{row.title} <Visibility value={row.visibility} /></p>
                <p class="sub">
                    {#if row.code}<span>{row.code}</span>{/if}
                    <Dept of={department(row.department)} />
                    {#if router.dock}
                        <span>{labelOf(meta?.sopCategories, row.category)}</span>
                        {#if row.version}<span>Version {row.version}</span><span>{ago(row.releasedAt)}</span>{:else}<span>Draft</span>{/if}
                    {/if}
                </p>
            {:else if column.key === 'category'}
                <span class="text-muted">{labelOf(meta?.sopCategories, row.category)}</span>
            {:else if column.key === 'version'}
                {#if row.version > 0}
                    <p>Version {row.version}</p>
                    <p class="sub">{ago(row.releasedAt)}</p>
                {:else}
                    <Badge status={{ label: 'Draft', tone: 'grey' }} />
                {/if}
            {:else if column.key === 'status'}
                {#if row.version === 0}
                    <span class="text-dim">Unreleased</span>
                {:else if !row.requireAck}
                    <span class="text-dim">Not required</span>
                {:else if row.acknowledged}
                    <Badge status={{ label: 'Acknowledged', tone: 'green' }} />
                {:else}
                    <Badge status={{ label: 'To acknowledge', tone: 'amber' }} />
                {/if}
            {/if}
        {/snippet}
    </DataTable>
</div>

{#if creating}
    <Modal title="New SOP" width={560} onclose={() => (creating = null)}>
        <div class="grid grid-cols-[140px_1fr] gap-3">
            <TextField label="Code" bind:value={creating.code} maxlength={24} placeholder="SOP-12" />
            <TextField label="Title" bind:value={creating.title} maxlength={120} />
        </div>
        <Select label="Category" bind:value={creating.category} options={meta.sopCategories} />
        {#if homes.length > 1}<Select label="Department" bind:value={creating.department} options={homes} />{/if}
        <label class="flex items-center gap-3">
            <Toggle checked={creating.requireAck} onchange={(v) => (creating.requireAck = v)} />
            <span class="text-sm">Require acknowledgement for every version</span>
        </label>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (creating = null)}>Cancel</Button>
            <Button disabled={busy || !creating.title.trim()} onclick={create}>Start draft</Button>
        {/snippet}
    </Modal>
{/if}


<style>
    /* The docked table puts secondary fields under each name. */
    :global(.narrow) .page :global(table) { min-width: 0; }
</style>
