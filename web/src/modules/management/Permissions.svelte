<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { onPush } from '$lib/api.js'
    import { beforeClose, consumeIntent, open } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { toast, confirm } from '$lib/ui.svelte.js'
    import { throttledReload } from '$lib/reload.js'
    import Dept from '$lib/components/Dept.svelte'
    import PermissionPanel from './PermissionPanel.svelte'
    import ScopeRules from './ScopeRules.svelte'
    import { mcall, explain } from './api.js'

    let { tab } = $props()
    let departments = $state.raw([])
    let chosen = $state(null)
    let error = $state('')
    let loaded = $state(false)
    let version = $state(0)
    let request = 0
    let mode = $state('roles')
    let special = $state({ count: 0, busy: false })
    const modes = { roles: 'Role permissions', category: 'Categories', everyone: 'Everyone' }
    const drafts = $state({})
    const dept = $derived(departments.find(d => d.id === chosen) ??
        departments.find(d => d.id === session.me?.primary) ?? departments[0])
    const busy = $derived(special.busy || Object.values(drafts).some(d => d.busy))
    const count = id => Object.keys(drafts[id]?.pending ?? {}).length
    const unsaved = $derived(departments.reduce((n, d) => n + count(d.id), special.count))

    async function select(id, next = mode) {
        if (busy) { toast('Wait for this department to finish saving.'); return }
        if (mode === next && id === dept?.id) return
        if (special.count && !await confirm({ title: 'Discard unsaved changes?',
            body: 'Your changes in ' + modes[mode] + ' will be lost.', confirm: 'Discard changes', danger: true })) return
        special = { count: 0, busy: false }
        mode = next
        if (id != null) chosen = id
    }
    async function refresh() {
        const id = ++request
        try {
            const next = await mcall('management.overview')
            if (id !== request) return
            departments = next.departments
            for (const key of Object.keys(drafts)) {
                if (!departments.some(d => String(d.id) === key)) {
                    if (count(key)) toast('A department is no longer available. Its unsaved changes were cleared.', 'error')
                    delete drafts[key]
                }
            }
            error = ''
            version++
        } catch (err) {
            if (id === request) error = explain(err)
        } finally { if (id === request) loaded = true }
    }
    $effect(() => {
        const link = consumeIntent(tab.key)
        if (link?.department) untrack(() => select(link.department, 'roles'))
    })
    $effect(() => {
        const reload = throttledReload(refresh, 350)
        const stops = ['management.changed', 'policy.changed'].map(event => onPush(event, reload))
        refresh()
        return () => { request++; stops.forEach(stop => stop()); reload.cancel() }
    })
    $effect(() => beforeClose(tab.key, () => {
        if (busy) { toast('Wait for the changes to finish saving.'); return false }
        return !unsaved || confirm({
            title: 'Discard unsaved permissions?',
            body: 'Closing Permissions will discard ' + unsaved + (unsaved === 1 ? ' change.' : ' changes across your departments.'),
            confirm: 'Discard changes', danger: true,
        })
    }))
    function remember(id, pending, saving) { drafts[id] = { pending, busy: saving } }
</script>

<div class="page permissions" data-draft-scope={dept?.id}>
    <header class="card head">
        <div class="min-w-0 flex-1">
            <h1>Permissions</h1>
            {#if mode === 'everyone'}
                <div class="facts">All departments</div>
            {:else if dept}
                <div class="facts"><Dept of={dept} /><span class="wrap-anywhere">{dept.name}</span></div>
            {/if}
        </div>
        {#if dept && !error}
            <div class="modes" role="group" aria-label="Permission settings">
                {#each Object.entries(modes) as [key, label]}
                    <button type="button" disabled={busy} aria-pressed={mode === key} onclick={() => select(dept.id, key)}>{label}</button>
                {/each}
            </div>
            {#if departments.length > 1 && mode !== 'everyone'}
                <select aria-label="Manage department" data-no-draft disabled={busy} value={dept.id}
                    onchange={event => { const id = Number(event.currentTarget.value); event.currentTarget.value = String(dept.id); select(id) }}>
                    {#each departments as d (d.id)}
                        <option value={d.id}>{d.short}{count(d.id) ? ' · ' + count(d.id) + ' unsaved' : ''}</option>
                    {/each}
                </select>
            {/if}
            {#if mode !== 'everyone'}
                <Button size="sm" variant="subtle" onclick={() => open('management', { department: dept.id, section: 'roles' })}>Manage roles</Button>
            {/if}
            {#if dept.can.audit && mode !== 'everyone'}
                <Button size="sm" variant="subtle" onclick={() => open('management', { department: dept.id, section: 'audit' })}>Audit log</Button>
            {/if}
        {/if}
    </header>
    {#if error}
        <p role="alert" class="text-sm text-danger">{error}</p><div><Button onclick={refresh}>Try again</Button></div>
    {:else if !loaded}
        <p role="status" class="text-sm text-muted">Loading departments…</p>
    {:else if !dept}
        <p class="text-sm text-muted">You have no departments to manage.</p>
    {:else}
        {#key mode + ':' + dept.id}
            {#if mode === 'roles'}
                <PermissionPanel {dept} {version} draft={drafts[dept.id]} {remember} showEveryone={() => select(dept.id, 'everyone')} />
            {:else}
                <ScopeRules {dept} {mode} {version} report={(count, busy) => { special = { count, busy } }} />
            {/if}
        {/key}
    {/if}
</div>

<style>
    .permissions { gap: 13px; }
    .modes { display: flex; flex-wrap: wrap; padding: 3px; gap: 2px; background: var(--card); border-radius: var(--radius); }
    .modes button { padding: 6px 10px; border-radius: 5px; font-size: 13px; font-weight: 600; color: var(--text-muted); }
    .modes button:hover { background: var(--card-hover); color: var(--text); }
    .modes button[aria-pressed="true"] { background: var(--chosen); color: var(--text); }
    select { height: 32px; max-width: 100%; padding: 0 10px; font-size: 13px; }
    :global(.narrow) .permissions { gap: 9px; }
    :global(.narrow) .head { gap: 6px; }
    :global(.narrow) .head > div:first-child { flex-basis: 100%; }
    :global(.narrow) .head .facts { gap: 6px; }
</style>
