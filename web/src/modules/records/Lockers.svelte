<script>
    // Evidence lockers of the departments where the viewer holds evidence.lockers. Retired lockers stay in the
    // custody history but take no new evidence.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, errorText } from '$lib/api.js'
    import { department } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { recordError } from './common.js'

    let { onclose } = $props()

    let rows = $state(null)
    let departments = $state([])
    let error = $state(null)
    let saving = $state(null)

    async function load() {
        try {
            const result = await call('records.lockers.list', { all: true })
            rows = (result.rows ?? []).filter((r) => r.manage).map((r) => ({ ...r, departmentId: r.department?.id ?? null }))
            departments = (result.departments ?? []).map((id) => ({ value: id, label: department(id)?.short ?? `#${id}` }))
            error = null
        } catch (err) {
            error = errorText(err)
        }
    }

    $effect(() => {
        load()
    })

    function add() {
        rows = [...rows, { id: null, name: '', location: '', active: true, departmentId: departments[0]?.value ?? null, key: Date.now() }]
    }

    async function save(row) {
        saving = row.id ?? row.key
        try {
            await call('records.lockers.save', { ...(row.id ? { id: row.id } : {}), name: row.name, location: row.location ?? '', active: row.active, ...(row.departmentId ? { department: row.departmentId } : {}) })
            toast('Locker saved', 'success')
            await load()
        } catch (err) {
            toast(recordError(err) ?? errorText(err), 'error')
        } finally {
            saving = null
        }
    }
</script>

<Modal title="Evidence lockers" width={760} {onclose}>
    {#if error}
        <p class="text-sm text-danger">{error}</p>
    {:else if !rows}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        {#each rows as row (row.id ?? row.key)}
            <div class="grid grid-cols-[minmax(0,1fr)_minmax(0,1fr)_110px_auto_auto] items-end gap-3 bg-surface p-3">
                <TextField label="Name" bind:value={row.name} maxlength={64} />
                <TextField label="Location" bind:value={row.location} maxlength={160} />
                {#if row.departmentId === null && row.id}
                    <p class="label pb-2.5">Shared</p>
                {:else}
                    <Select label="Department" bind:value={row.departmentId} options={departments} />
                {/if}
                <label class="label flex flex-col gap-2">Active <Toggle checked={row.active} onchange={(v) => (row.active = v)} /></label>
                <Button size="sm" disabled={saving !== null || !row.name.trim()} onclick={() => save(row)}>Save</Button>
            </div>
        {:else}
            <p class="text-sm text-dim">No lockers you manage yet.</p>
        {/each}
    {/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={!rows || departments.length === 0} onclick={add}>Add locker</Button>
        <Button onclick={onclose}>Done</Button>
    {/snippet}
</Modal>
