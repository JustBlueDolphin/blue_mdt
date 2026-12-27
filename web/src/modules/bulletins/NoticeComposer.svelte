<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call } from '$lib/api.js'
    import { dateTime, toLocalInput } from '$lib/format.js'
    import { department, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { noticeError, receiptKey } from './notice.js'

    let { homes, previous = null, onclose, onpublished } = $props()

    // Pin the base version when the form opens. A push must never silently
    // overwrite a newer version with a form that was started on the old one.
    const base = untrack(() => previous)
    const choices = $derived(homes.map(home => ({ value: home.id, label: department(home.id)?.short ?? '#' + home.id })))
    let home = $state(untrack(() => base?.department ?? homes.find(d => d.id === session.me.primary)?.id ?? homes[0]?.id))
    let role = $state(base?.role ?? 0)
    let title = $state(base?.title ?? '')
    let body = $state(base?.body ?? '')
    let blocking = $state(base?.blocking ?? false)
    let expires = $state(base?.expiresAt && !base.expired ? toLocalInput(base.expiresAt) : '')
    let error = $state('')
    let busy = $state(false)
    const owner = $derived(homes.find(item => item.id === home))
    const roles = $derived(Array.isArray(owner?.roles) ? owner.roles : [])
    const audience = $derived([{ value: 0, label: 'All department staff' }, ...roles.map(r => ({ value: r.id, label: r.name }))])
    const target = $derived(audience.find(item => item.value === role))
    const expiresAt = $derived(expires ? Math.floor(new Date(expires).getTime() / 1000) : false)
    const valid = $derived(owner && target && title.trim() && body.trim() && (!blocking || owner.canBlock))
    const version = (base?.version ?? 0) + 1

    function changeHome(value) {
        home = value
        role = 0
        blocking = false
    }

    function shortcut(hours) {
        expires = hours ? toLocalInput(Math.floor(Date.now() / 1000) + hours * 3600) : ''
    }

    async function publish() {
        if (!valid || busy) return
        const now = Date.now() / 1000
        if (expires && (!Number.isFinite(expiresAt) || expiresAt <= now || expiresAt > now + 366 * 86400)) {
            error = 'Choose a future expiry within the next year.'
            return
        }
        const generation = session.generation
        busy = true
        error = ''
        try {
            const saved = await call('bulletins.notices.publish', {
                ...(base ? receiptKey(base) : {}), department: home, role, blocking, expiresAt, title: title.trim(), body: body.trim(),
            })
            if (!session.open || session.generation !== generation) return
            toast(base ? 'New version published' : 'Notice published', 'success')
            onpublished(saved)
        } catch (err) {
            error = noticeError(err)
        } finally { busy = false }
    }
</script>

<Modal title={base ? 'Publish version ' + version : 'New notice'} width={640} draftKey={false} onclose={() => !busy && onclose()}>
    <div class="grid grid-cols-2 gap-3">
        <Select label="Department" value={home} options={choices} disabled={busy || !!base || homes.length === 1} onchange={changeHome} />
        <Select label="Audience" bind:value={role} options={audience} disabled={busy} />
    </div>
    {#if !target}<p class="text-sm text-danger">This role has been removed. Choose a new audience.</p>{/if}
    <TextField label="Title" bind:value={title} maxlength={120} placeholder="What staff need to know" disabled={busy} />
    <TextArea label="Notice" bind:value={body} rows={6} maxlength={4000} placeholder="Include the change, when it takes effect and any action staff should take." disabled={busy} />
    <div class="flex flex-wrap items-end gap-3">
        <TextField label="Expires (local time)" type="datetime-local" bind:value={expires} class="min-w-48 flex-1" disabled={busy} />
        <div class="chips">
            {#each [8, 24, 168, 0] as hours}
                <button class="chip" class:on={!expires && !hours} disabled={busy} onclick={() => shortcut(hours)}>
                    {hours === 168 ? '7 days' : hours ? hours + 'h' : 'Never'}
                </button>
            {/each}
        </div>
    </div>
    {#if owner?.canBlock}
        <label class="flex cursor-pointer items-start gap-3 py-1">
            <input class="mt-1" type="checkbox" bind:checked={blocking} disabled={busy} />
            <span>
                <span class="block text-[15px] font-semibold text-text">Require acknowledgement</span>
                <span class="block text-sm text-muted">Staff in this audience must acknowledge this version before using the MDT. They can always close it.</span>
            </span>
        </label>
    {/if}
    <p class="wrap-anywhere text-sm text-muted" aria-live="polite">
        {department(home)?.short} · {target?.label ?? 'Select an audience'} · {blocking ? 'Blocking notice' : 'Information only'}
        · {expiresAt ? 'Expires ' + dateTime(expiresAt) : 'No expiry'}
        {#if base}<span class="mt-1 block">Earlier receipts stay on version {base.version}. {blocking ? 'Everyone in the new audience must acknowledge again.' : 'Read tracking starts again.'}</span>{/if}
    </p>
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={onclose}>Cancel</Button>
        <Button disabled={!valid || busy} onclick={publish}>
            {busy ? 'Publishing…' : blocking ? 'Publish blocking notice' : base ? 'Publish version ' + version : 'Publish notice'}
        </Button>
    {/snippet}
</Modal>
