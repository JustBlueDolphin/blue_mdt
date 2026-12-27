<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { department, session } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Field from '$lib/components/Field.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import TextArea from '$lib/components/TextArea.svelte'

    let { append } = $props()
    let rows = $state([]), key = $state(null), editing = $state(false)
    let text = $state(''), error = $state(''), busy = $state(false)
    let scope = $state(null), stale = $state(false)
    const name = $derived(department(scope)?.short ?? 'your department')
    const chosen = $derived(scope === session.me?.primary && rows.find(r => r.key === key))
    const suggested = $derived(rows.filter(r => r.suggested))
    const other = $derived(rows.filter(r => !r.suggested))

    async function show(preferred) {
        if (busy) return
        busy = true
        const current = session.me?.primary
        try {
            const list = await call('records.templates')
            if (current !== session.me?.primary) return
            if (!list?.length) return toast('No report templates are available for this department.', 'error')
            scope = current
            rows = list
            key = list.find(r => r.key === preferred)?.key ?? list[0].key
            editing = stale = false
            text = ''
            error = ''
        } catch (err) { toast(errorText(err), 'error') }
        finally { busy = false }
    }

    async function leave(action) {
        if (busy) return
        if (editing && text !== chosen.body && !await confirm({
            title: 'Discard template changes?', body: 'Your edits to ' + chosen.name + ' have not been saved.',
            confirm: 'Discard changes', danger: true,
        })) return
        if (action === 'reload' || (stale && action === 'cancel')) return show(key)
        editing = stale = false
        text = error = ''
        if (action === 'close') rows = []
    }

    async function save() {
        if (busy || stale || !chosen?.manage || !text.trim()) return
        busy = true
        try {
            const result = await call('records.saveTemplate', { key, body: text, version: chosen.version, department: scope })
            if (!chosen) return
            Object.assign(chosen, result)
            editing = false
            text = error = ''
            toast('Department template saved', 'success')
        } catch (err) {
            stale = err.code === 'stale'
            error = stale ? 'Someone changed this template. Copy any edits you want to keep, then reload the saved wording.' : errorText(err)
        }
        finally { busy = false }
    }

    function insert() {
        if (busy || !chosen || !append) return
        try {
            if (!append(chosen.body)) {
                error = 'The narrative could not be updated. Check that it is still editable.'
                return
            }
            rows = []
        } catch (err) { error = errorText(err) }
    }
</script>

<button type="button" class="label px-1 hover:text-text" disabled={busy} onclick={() => show()}>Templates</button>
{#if chosen}
    <Modal title="Report templates" draftKey={false} onclose={() => leave('close')}>
        <Field label="Template">
            <select class="h-9 min-w-0 px-2.5 text-sm" aria-label="Template" bind:value={key} disabled={editing || busy} onchange={() => error = ''}>
                {#if suggested.length}
                    <optgroup label={'Suggested for ' + name}>
                        {#each suggested as row (row.key)}<option value={row.key}>{row.name}</option>{/each}
                    </optgroup>
                {/if}
                {#if other.length}
                    <optgroup label={suggested.length ? 'Other templates' : 'All templates'}>
                        {#each other as row (row.key)}<option value={row.key}>{row.name}</option>{/each}
                    </optgroup>
                {/if}
            </select>
        </Field>
        {#if editing}
            <TextArea label="Department wording" bind:value={text} rows={8} maxlength={2000} disabled={busy} />
            <p class="text-sm text-muted">Changes apply to future uses by {name}. Leave names, case details and private information out.</p>
        {:else}
            <div>
                <p class="mb-2 text-sm text-muted">{name} · {chosen.version ? 'Saved wording · Version ' + chosen.version : 'Starter wording'}</p>
                <p class="whitespace-pre-wrap wrap-anywhere bg-surface p-3 text-sm leading-6">{chosen.body}</p>
            </div>
            <p class="text-sm text-muted">Adds these prompts to the end of the narrative. Existing text stays in place.</p>
        {/if}
        {#if error}<p role="alert" class="text-danger">{error}</p>{/if}
        {#snippet footer()}
            {#if editing}
                <Button variant="subtle" disabled={busy} onclick={() => leave('cancel')}>Cancel</Button>
                {#if stale}
                    <Button disabled={busy} onclick={() => leave('reload')}>Reload template</Button>
                {:else}
                    <Button disabled={busy || !text.trim() || text.trim() === chosen.body} onclick={save}>Save template</Button>
                {/if}
            {:else}
                {#if chosen.manage}<Button variant="subtle" disabled={busy} onclick={() => { text = chosen.body; error = ''; editing = true }}>Edit template</Button>{/if}
                <Button disabled={busy || !append} onclick={insert}>{append ? 'Add to narrative' : 'Waiting for editor…'}</Button>
            {/if}
        {/snippet}
    </Modal>
{/if}
