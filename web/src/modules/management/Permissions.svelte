<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { onPush } from '$lib/api.js'
    import { beforeClose, consumeIntent, open } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import { toast, confirm } from '$lib/ui.svelte.js'
    import { throttledReload } from '$lib/reload.js'
    import Icon from '$lib/components/Icon.svelte'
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
    let roleLink = $state.raw(null)
    let everyoneFilter = $state('')
    let special = $state({ count: 0, busy: false })
    const modes = { roles: 'Role permissions', category: 'Categories', everyone: 'Everyone' }
    const drafts = $state({})
    const dept = $derived(departments.find(d => d.id === chosen) ??
        departments.find(d => d.id === session.me?.primary) ?? departments[0])
    const busy = $derived(special.busy || Object.values(drafts).some(d => d.busy))
    const count = id => Object.keys(drafts[id]?.pending ?? {}).length
    const roleChanges = $derived(departments.reduce((n, d) => n + count(d.id), 0))
    const unsaved = $derived(roleChanges + special.count)

    async function select(id, next = mode, role = null, permission = '') {
        if (busy) { toast('Wait for this department to finish saving.'); return }
        if (mode === next && id === dept?.id && role == null) return
        if (special.count && !await confirm({ title: 'Discard unsaved changes?',
            body: 'Your changes in ' + modes[mode] + ' will be lost.', confirm: 'Discard changes', danger: true })) return
        special = { count: 0, busy: false }
        // A new object also handles following the same link again after selecting a different role.
        roleLink = role == null ? null : { department: id, role: Number(role) }
        everyoneFilter = permission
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
            if (id !== request) return
            // Recheck the selected department separately on a transient list failure.
            // Unmounting the editor would lose unsaved category or Everyone settings.
            if (dept && ['no_response', 'server_error', 'busy', 'cooldown'].includes(err?.code)) {
                toast('Could not refresh departments. ' + explain(err), 'error')
                version++
            } else error = explain(err)
        } finally { if (id === request) loaded = true }
    }
    $effect(() => {
        const link = consumeIntent(tab.key)
        if (link?.department) untrack(() => select(Number(link.department), 'roles', link.role))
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
    function remember(id, pending, saving, role) { drafts[id] = { pending, busy: saving, role } }
</script>

<div class="page permissions" data-draft-scope={dept?.id}>
    <header class="card head">
        <h1>Permissions</h1>
        {#if dept && !error}
            {#if mode === 'everyone'}
                <span class="scope text-sm text-muted">All departments</span>
            {:else}
                <select aria-label="Manage department" data-no-draft disabled={busy} value={dept.id}
                    onchange={event => { const id = Number(event.currentTarget.value); event.currentTarget.value = String(dept.id); select(id) }}>
                    {#each departments as d (d.id)}
                        <option value={d.id}>{d.short} · {d.name}{count(d.id) ? ' · ' + count(d.id) + ' unsaved' : ''}</option>
                    {/each}
                </select>
            {/if}
            <div class="modes" role="group" aria-label="Permission settings">
                {#each Object.entries(modes) as [key, label]}
                    <button type="button" disabled={busy} aria-label={label} aria-pressed={mode === key}
                        aria-describedby={key === 'roles' && roleChanges ? 'permissions-unsaved-count' : undefined}
                        onclick={() => select(dept.id, key)}>
                        {label}
                        {#if key === 'roles' && roleChanges}
                            <span id="permissions-unsaved-count" class="pending">{roleChanges}<span class="sr-only"> unsaved role {roleChanges === 1 ? 'change' : 'changes'}</span></span>
                        {/if}
                    </button>
                {/each}
            </div>
            {#if mode !== 'everyone'}
                <div class="actions">
                    {#if dept.can.audit}
                        <Button size="sm" variant="subtle" onclick={() => open('management', { department: dept.id, section: 'audit' })}><Icon name="history" size={15} />Audit log</Button>
                    {/if}
                    <Button size="sm" variant="outline" onclick={() => open('management', { department: dept.id, section: 'roles' })}><Icon name="users" size={15} />Manage roles</Button>
                </div>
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
                <PermissionPanel {dept} {version} {roleLink} draft={drafts[dept.id]} {remember}
                    showEveryone={permission => select(dept.id, 'everyone', null, permission)} />
            {:else}
                <ScopeRules {dept} {mode} {version} {everyoneFilter} report={(count, busy) => { special = { count, busy } }} />
            {/if}
        {/key}
    {/if}
</div>

<style>
    .permissions { gap: 12px; min-width: 0; }
    .head { gap: 8px 14px; }
    select { height: 36px; min-width: 0; width: min(280px, 100%); padding: 0 10px; font-size: 14px; }
    .scope { margin-right: 8px; }
    .modes, .actions { display: flex; align-items: center; flex-wrap: wrap; }
    .modes { padding: 3px; gap: 2px; background: var(--card); border-radius: var(--radius); }
    .modes button {
        min-height: 30px; padding: 4px 11px; border-radius: var(--radius-sm); font-size: 13px;
        font-weight: 600; color: var(--text-muted);
    }
    .modes button:hover:not(:disabled) { background: var(--card-hover); color: var(--text); }
    .modes button[aria-pressed="true"] { background: var(--chosen); color: var(--text); }
    .pending { margin-left: 5px; color: var(--tone-amber); }
    .actions { margin-left: auto; gap: 4px; }
    :global(#app .tablet.narrow) .permissions { gap: 8px; overflow-y: auto; }
    :global(#app .tablet.narrow) .head { gap: 6px; }
    :global(.narrow) select { flex: 1 1 164px; width: auto; height: 32px; }
    :global(.narrow) .modes { flex: 1 1 100%; }
    :global(.narrow) .modes button { flex: auto; padding-inline: 6px; }
    :global(.narrow) .actions { margin-left: 0; }
    :global(.narrow) .actions :global(button) { height: 28px; }
</style>
