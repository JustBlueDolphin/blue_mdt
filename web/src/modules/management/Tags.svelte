<script>
    // Tags: name, colour, which departments may use them and whether the public sees them. A tag that names
    // departments is edited by people who manage tags in each of them; a tag for everyone by super-admins only.
    import { Button } from '$kit'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Setting from './Setting.svelte'
    import ColourField from './ColourField.svelte'
    import { department } from '$lib/session.svelte.js'
    import { loadTags } from '$lib/tags.svelte.js'
    import { confirm } from '$lib/ui.svelte.js'
    import TagChip from '$lib/components/TagChip.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import { explain, mcall, save } from './api.js'

    let { overview, version = 0, focusedTag, clearTag } = $props()

    let data = $state(null)
    let error = $state(null)
    let editing = $state(null)
    let busy = $state(false)

    async function load() {
        try {
            data = await mcall('management.tags')
            error = null
        } catch (err) {
            error = explain(err)
        }
    }

    $effect(() => {
        version
        load()
    })

    const all = $derived(overview.departments)
    const deptOf = (id) => all.find((d) => d.id === id) ?? department(id) ?? { short: `#${id}` }
    // Departments the editor may put on a tag.
    const choosable = $derived(data?.superadmin ? all : all.filter((d) => (data?.scope ?? []).includes(d.id)))
    const canCreate = $derived(data && data.writable !== false && (data.superadmin || (data.scope ?? []).length > 0))

    function edit(tag) {
        editing = tag
            ? { id: tag.id, name: tag.name, colour: tag.colour, description: tag.description ?? '', public: tag.public, departments: [...(tag.departments ?? [])], acl: tag.acl ?? null }
            : { id: null, name: '', colour: '#1971c2', description: '', public: false, departments: data.superadmin ? [] : choosable.slice(0, 1).map((d) => d.id), acl: null }
    }

    function flip(id) {
        const at = editing.departments.indexOf(id)
        if (at >= 0) editing.departments.splice(at, 1)
        else editing.departments.push(id)
    }

    async function commit() {
        busy = true
        const { id, name, colour, description, public: isPublic, departments, acl } = editing
        const done = await save('management.tags.save', { id: id ?? undefined, name, colour, description, public: isPublic, departments: departments.length ? departments : false, acl }, id ? 'Tag saved' : 'Tag created')
        busy = false
        if (done) {
            editing = null
            loadTags(true)
        }
    }

    async function remove(tag) {
        const body = tag.uses == null ? 'This removes the tag from every record where it is applied.'
            : tag.uses ? `This removes the tag from ${tag.uses} ${tag.uses === 1 ? 'record' : 'records'}.` : 'Nothing uses it yet.'
        const ok = await confirm({ title: `Delete ${tag.name}?`, body, confirm: 'Delete', danger: true })
        if (ok && (await save('management.tags.delete', { id: tag.id }, 'Tag deleted'))) loadTags(true)
    }
</script>

{#if error}
    <p class="text-sm text-danger" role="alert">{error}</p>
    <div><Button onclick={load}>Try again</Button></div>
{:else if !data}
    <p class="text-sm text-dim">Loading…</p>
{:else}
    <Card title="Tags" count={data.tags.length}>
        {#snippet actions()}
            {#if canCreate}<Button size="sm" onclick={() => edit(null)}><Icon name="plus" size={15} /> New tag</Button>{/if}
        {/snippet}
        <p class="text-[13px] text-muted">Only super-admins can change tags shared by all departments.</p>
        {#if data.writable === false}<p class="text-[13px] text-dim">Tags are temporarily read only.</p>{/if}
        {#if focusedTag}
            <div><Button size="sm" variant="subtle" onclick={clearTag}>Show all tags</Button></div>
        {/if}
        {#each data.tags.filter(tag => !focusedTag || tag.id === focusedTag) as tag (tag.id)}
            <div class="row flex-wrap">
                <div class="tag-name min-w-0 flex-1 basis-56 wrap-anywhere">
                    <TagChip {tag} small />
                    {#if tag.description}<p class="sub">{tag.description}</p>{/if}
                </div>
                <div class="flex w-60 max-w-full flex-wrap items-center gap-2 text-[13px] text-muted">
                    {#each tag.departments ?? [] as id (id)}
                        <Dept of={deptOf(id)} />
                    {:else}
                        All departments
                    {/each}
                </div>
                <div class="w-24"><Badge status={tag.public ? { label: 'Public', tone: 'blue' } : { label: 'Internal', tone: 'grey' }} /></div>
                {#if tag.uses != null}<span class="w-20 text-[13px] text-muted">{tag.uses} {tag.uses === 1 ? 'use' : 'uses'}</span>{/if}
                <div class="flex w-36 justify-end gap-1">
                    {#if tag.editable}
                        <Button variant="subtle" size="sm" onclick={() => edit(tag)}>Edit</Button>
                        <Button variant="danger" size="sm" onclick={() => remove(tag)}>Delete</Button>
                    {/if}
                </div>
            </div>
        {:else}
            <p class="text-sm text-dim">{focusedTag ? 'This tag is no longer available.' : 'No tags yet.' + (canCreate ? ' Create one to label records.' : '')}</p>
        {/each}
    </Card>
{/if}

{#if editing}
    <Modal title={editing.id ? 'Edit tag' : 'New tag'} width={520} onclose={() => (editing = null)}>
        <div class="flex gap-3">
            <TextField class="flex-1" label="Name" bind:value={editing.name} maxlength={48} />
            <ColourField bind:value={editing.colour} />
        </div>
        <TextField label="Description" bind:value={editing.description} maxlength={255} />
        <fieldset>
            <legend class="label mb-2">Departments that can use this tag</legend>
            <div class="flex flex-wrap gap-1">
                {#each choosable as d (d.id)}
                    <button class="chip" class:on={editing.departments.includes(d.id)} aria-pressed={editing.departments.includes(d.id)} onclick={() => flip(d.id)}><Dept of={d} /></button>
                {/each}
            </div>
            <p class="sub">
                {#if editing.departments.length}
                    Only {editing.departments.map((id) => deptOf(id).short).join(', ')} can use this tag.
                {:else if data.superadmin}
                    Leave all departments unselected to let everyone use this tag.
                {:else}
                    Choose at least one department.
                {/if}
            </p>
        </fieldset>
        <Setting label="Show this tag on public records" checked={editing.public} onchange={(v) => (editing.public = v)} />
        {#if editing.acl}<p class="text-[13px] text-muted">Saving keeps the existing restrictions on who can see this tag.</p>{/if}
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (editing = null)}>Cancel</Button>
            <Button disabled={busy || !editing.name.trim() || (!data.superadmin && editing.departments.length === 0)} onclick={commit}>{editing.id ? 'Save changes' : 'Create tag'}</Button>
        {/snippet}
    </Modal>
{/if}

<style>
    .tag-name > :global(span) { height: auto; min-height: 22px; }
    :global(.narrow) .row > div { width: auto; }
    :global(.narrow) .row > div:first-child { flex-basis: 100%; }
    :global(.narrow) .row > div:last-child { margin-left: auto; }
    :global(.narrow) .row > div:last-child:not(:has(button)) { display: none; }
</style>
