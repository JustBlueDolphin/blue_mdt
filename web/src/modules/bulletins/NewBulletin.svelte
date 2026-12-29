<script>
    // Posting a bulletin: details here, the text on the bulletin's own page in the shared editor.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call } from '$lib/api.js'
    import { open } from '$lib/router.svelte.js'
    import { department, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { explain, fromDateInput } from './common.js'

    let { meta, onclose } = $props()

    const homes = $derived(meta.create.bulletins.map((id) => ({ value: id, label: department(id)?.short ?? `#${id}` })))
    let form = $state({ title: '', category: 'general', expires: '', pinned: false, department: null })
    let busy = $state(false)

    $effect(() => {
        if (form.department === null) form.department = meta.create.bulletins.includes(session.me?.primary) ? session.me.primary : (meta.create.bulletins[0] ?? null)
    })

    const canPin = $derived(meta.pin.includes(form.department))

    async function post() {
        if (busy || !form.title.trim()) return
        busy = true
        try {
            const { id } = await call('bulletins.create', {
                title: form.title.trim(), category: form.category, expiresAt: fromDateInput(form.expires), pinned: canPin && form.pinned, department: form.department,
            })
            toast('Bulletin posted', 'success')
            onclose()
            open('bulletin', { id })
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }
</script>

<Modal title="New bulletin" width={560} {onclose}>
    <TextField label="Title" bind:value={form.title} maxlength={120} placeholder="What officers need to know" onenter={post} />
    <div class="grid grid-cols-2 gap-3">
        <Select label="Category" bind:value={form.category} options={meta.bulletinCategories} />
        <TextField label="Expires" type="date" bind:value={form.expires} hint="Leave blank for no expiry." />
    </div>
    {#if homes.length > 1}
        <Select label="Department" bind:value={form.department} options={homes} />
    {/if}
    {#if canPin}
        <label class="flex items-center gap-3">
            <Toggle checked={form.pinned} onchange={(v) => (form.pinned = v)} />
            <span class="text-sm">Pin to the top of the board</span>
        </label>
    {/if}
    <p class="text-[13px] text-muted">Posting adds the title to the board. Write the bulletin on the next page.</p>
    {#snippet footer()}
        <Button variant="subtle" onclick={onclose}>Cancel</Button>
        <Button disabled={busy || !form.title.trim()} onclick={post}>Post bulletin</Button>
    {/snippet}
</Modal>
