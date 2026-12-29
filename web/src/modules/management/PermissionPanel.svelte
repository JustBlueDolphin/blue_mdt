<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { router } from '$lib/router.svelte.js'
    import { toast, confirm } from '$lib/ui.svelte.js'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import PermissionRule from './PermissionRule.svelte'
    import PermissionReview from './PermissionReview.svelte'
    import { mcall, explain, save } from './api.js'
    import { effectOf, groups } from './matrix.js'
    import { keyOf, labels, payload, previewAccess, reconcile, updateEdit } from './access.js'

    let { dept, version, draft, remember, roleLink, showEveryone } = $props()
    let data = $state.raw(null)
    let pending = $state(untrack(() => ({ ...draft?.pending })))
    let wanted = $state(untrack(() => draft?.role ?? null))
    let permission = $state(null)
    let byRole = $state(true)
    let roleQuery = $state('')
    let query = $state('')
    let category = $state('')
    let filter = $state('')
    let error = $state('')
    let notice = $state('')
    let saveError = $state('')
    let busy = $state(false)
    let refreshing = $state(false)
    let review = $state(false)
    let batch = $state.raw(null)
    let collapsed = $state({})
    let browsing = $state(false)
    let directory = $state()
    let width = $state(0)
    const compact = $derived(router.dock || (width > 0 && width < 760))
    let request = 0

    const plan = $derived(data && previewAccess(data, pending))
    const roles = $derived([...(plan?.roles ?? [])].sort((a, b) => Number(!!b.defaultRole) - Number(!!a.defaultRole) || a.name.localeCompare(b.name)))
    const role = $derived(roles.find(r => r.id === wanted) ?? roles.find(r => r.editable) ?? roles[0])
    const roleResults = $derived(roles.filter(r => r.name.toLowerCase().includes(roleQuery.trim().toLowerCase())))
    const cellFor = (r, p) => plan.cells[keyOf(r.id, p.name)]
    const categories = $derived(plan ? groups(plan.permissions, '').map(g => g.name).sort() : [])
    const choices = [
        ['', 'All access'], ['allowed', 'Allowed'], ['unset', 'Not granted'], ['denied', 'Denied'],
        ['direct', 'Set here'], ['default', 'Default'], ['everyone', 'From Everyone'], ['locked', 'Locked'], ['pending', 'Unsaved'],
    ]
    function matches(c) {
        if (!filter) return true
        if (filter === 'default') return !c.direct
        if (filter === 'everyone') return c.source === 'everyone'
        if (filter === 'locked') return !!c.lock
        if (filter === 'pending') return !!c.change
        return c.state === filter || c[filter] === true
    }
    const priority = name => ['PD Management', 'Department training'].includes(name) ? 0
        : ['Department', 'Management'].includes(name) ? 1 : 2
    const visible = $derived.by(() => {
        if (!role) return []
        const source = filter ? plan.permissions.filter(p => byRole ? matches(cellFor(role, p)) : plan.roles.some(r => matches(cellFor(r, p)))) : plan.permissions
        return groups(source, query).filter(g => !category || g.name === category)
            .sort((a, b) => priority(a.name) - priority(b.name) || a.name.localeCompare(b.name))
    })
    const list = $derived(visible.flatMap(g => g.perms))
    const focus = $derived(list.find(p => p.name === permission) ?? list[0])
    const selectedEntry = $derived(byRole ? role?.id : focus?.name)
    const count = $derived(plan?.edits.length ?? 0)
    const changedRoles = $derived(roles.filter(r => r.edited).length)
    const disabled = $derived(busy || refreshing)
    $effect(() => { query; category; filter; collapsed = {} })
    $effect(() => {
        if (selectedEntry != null) directory?.querySelector('.entry[aria-pressed="true"]')?.scrollIntoView({ block: 'nearest' })
    })
    $effect(() => {
        const link = roleLink
        if (!link) return
        untrack(() => {
            if (link.department !== dept.id) return
            review = false
            batch = null
            roleQuery = ''
            clear()
            jump(link.role)
            if (data && !data.roles.some(r => r.id === link.role)) load()
        })
    })

    async function load() {
        if (busy) return
        const id = ++request
        refreshing = true
        try {
            const next = await mcall('management.matrix', { department: dept.id })
            if (id !== request) return
            next.roles = next.roles.map(r => ({ ...r, own: { ...r.own } }))
            const result = reconcile(next, pending)
            if (result.removed) notice = result.removed === 1
                ? 'Access changed. One edit is no longer available and was removed.'
                : 'Access changed. ' + result.removed + ' edits are no longer available and were removed.'
            else if (result.changed) notice = 'Another manager changed a rule in your draft. Review the conflict before saving.'
            else if (result.resolved) notice = 'Another manager already saved part of your draft. The matching edits were cleared.'
            else if (data && next.revision !== data.revision && Object.keys(pending).length) {
                notice = 'The department changed. Review the updated access before saving.'
            }
            if (data && next.revision !== data.revision) { review = false; batch = null }
            if (wanted != null && !next.roles.some(r => r.id === wanted)) {
                notice = 'That role is no longer available. Check the selected role before editing.'
                wanted = null
                browsing = true
            }
            data = next
            pending = result.pending
            error = ''
        } catch (err) {
            if (id === request) {
                error = explain(err)
                review = false
                batch = null
            }
        } finally { if (id === request) refreshing = false }
    }

    $effect(() => {
        version
        untrack(load)
        return () => { request++ }
    })
    $effect(() => {
        const entries = { ...pending }
        const locked = busy
        const selection = wanted
        untrack(() => remember(dept.id, entries, locked, selection))
    })
    $effect(() => {
        if (!count) review = false
    })

    function setMode(roleView) {
        byRole = roleView
        browsing = true
        collapsed = {}
    }
    function inspect(name) {
        permission = name
        byRole = false
        browsing = false
    }
    function jump(id, name) {
        if (id === 'everyone') return showEveryone(name)
        wanted = id
        if (!byRole) { clear(); roleQuery = '' }
        byRole = true
        browsing = false
        collapsed = {}
    }
    function clear() {
        query = filter = category = ''
        collapsed = {}
    }
    function choose(cell, effect) {
        if (disabled || cell.lock) return
        if (cell.change?.conflict) {
            const from = effectOf(data.roles.find(r => r.id === cell.role.id).own[cell.permission.name])
            delete pending[cell.key]
            updateEdit({ ...cell, own: from, change: null }, effect, pending)
        } else updateEdit(cell, effect, pending)
        saveError = ''
    }
    function undo(key) {
        if (disabled) return
        delete pending[key]
        saveError = ''
        if (!Object.keys(pending).length) { notice = ''; review = false }
    }
    function stageGroup(group, select) {
        const effect = select.value
        select.value = ''
        if (!effect || disabled) return
        const next = { ...pending }
        const changed = []
        for (const p of group.perms) {
            const cell = cellFor(role, p)
            if (cell.lock || cell.own === effect || cell.change?.conflict) continue
            changed.push(cell)
            updateEdit(cell, effect, next)
        }
        if (!changed.length) return toast('All matching rules are locked or already have this setting.')
        const preview = previewAccess(data, next)
        const applied = changed.map(cell => ({
            ...preview.cells[cell.key], change: { from: cell.own, to: effect }, previous: cell.label,
        }))
        batch = { title: role.name + ' · ' + group.name, applied, skipped: group.perms.length - applied.length, preview, next }
    }
    async function discard() {
        if (disabled || !await confirm({ title: 'Discard changes?', body: 'Clear the unsaved permission changes for ' + dept.short + '?',
            confirm: 'Discard changes', danger: true })) return
        pending = {}
        review = false
        notice = saveError = ''
        if (filter === 'pending') filter = ''
    }
    async function commit() {
        if (disabled || !review || !count || plan.blockers.length) return
        busy = true
        saveError = ''
        let stale = false
        const result = await save('management.matrix.save', payload(data, pending), null, err => {
            stale = ['stale', 'session_changed', 'no_permission'].includes(err.code)
            saveError = explain(err)
        })
        busy = false
        if (result) {
            const saved = result.changed ?? count
            toast(saved + (saved === 1 ? ' change saved' : ' changes saved') + ' for ' + dept.short, 'success')
            review = false
            pending = {}
            notice = ''
            if (filter === 'pending') filter = ''
            await load()
        } else if (stale) {
            review = false
            notice = saveError
            await load()
        }
    }
</script>

{#snippet filters()}
    <div class="filters">
        <SearchInput placeholder="Search permissions" class="search-rights" bind:value={query} />
        <select aria-label="Permission category" data-no-draft bind:value={category}>
            <option value="">All categories</option>
            {#each categories as name}<option value={name}>{name}</option>{/each}
        </select>
        <select aria-label="Access filter" data-no-draft bind:value={filter}>
            {#each choices as [value, label]}<option {value}>{label}</option>{/each}
        </select>
        {#if query || category || filter}
            <button class="minor" onclick={clear}>Clear filters</button>
        {/if}
    </div>
{/snippet}

{#snippet empty()}
    <div class="empty">
        <p>No permissions match these filters.</p>
        <Button size="sm" variant="subtle" onclick={clear}>Reset filters</Button>
    </div>
{/snippet}

{#snippet rule(cell)}
    <PermissionRule {cell} {byRole} busy={disabled} {choose} {inspect} {jump} {undo} />
{/snippet}

{#if error}
    <p class="text-sm text-danger" role="alert">{error}</p><div><Button onclick={load}>Try again</Button></div>
{:else if !data}
    <p role="status" class="text-sm text-muted">Loading permissions…</p>
{:else if !role}
    <p class="text-sm text-muted">Create a department role in Manage roles to assign permissions.</p>
{:else}
    <div class="access-panel" class:compact bind:clientWidth={width}>
        {#if notice}
            <div class="notice update" role="status">
                <span>{notice}</span>
                <button aria-label="Dismiss update" onclick={() => notice = ''}><Icon name="x" size={15} /></button>
            </div>
        {/if}
        <div class="layout">
            {#if !compact || browsing}
                <aside class="card directory" aria-label={byRole ? 'Department roles' : 'Permission directory'}>
                    <div class="view-switch" role="group" aria-label="Permission views">
                        <button aria-pressed={byRole} onclick={() => setMode(true)}><Icon name="users" size={15} />By role</button>
                        <button aria-pressed={!byRole} onclick={() => setMode(false)}><Icon name="lock" size={14} />By permission</button>
                    </div>
                    {#if byRole}
                        <div class="search-box"><SearchInput placeholder="Search roles" bind:value={roleQuery} /></div>
                        <header class="list-title">
                            <h2>Roles</h2>
                            <span role="status">{roleQuery ? roleResults.length + ' of ' : ''}{roles.length}</span>
                        </header>
                        {#key roleQuery}
                            <div class="scrolling" bind:this={directory}>
                                {#each roleResults as r (r.id)}
                                    <button class="entry" aria-pressed={r.id === role.id} onclick={() => jump(r.id)}>
                                        <strong>{r.name}</strong>
                                        <span class="markers">
                                            {#if !r.editable}<Icon name="lock" size={14} /><span class="sr-only">Read only</span>{/if}
                                            {#if r.id === role.id}<Icon name="check" size={17} />{/if}
                                        </span>
                                        <span class="note">
                                            {r.defaultRole ? 'Automatic base role · ' : r.admin ? 'Administrator · ' : ''}{r.allowed} allowed
                                            {#if r.edited}<span class="unsaved"> · {r.edited} unsaved</span>{/if}
                                        </span>
                                    </button>
                                {:else}
                                    <div class="empty">
                                        <p>No roles match your search.</p>
                                        <Button size="sm" variant="subtle" onclick={() => roleQuery = ''}>Clear search</Button>
                                    </div>
                                {/each}
                            </div>
                        {/key}
                    {:else}
                        {@render filters()}
                        <header class="list-title"><h2>Permissions</h2><span role="status">{list.length} of {plan.permissions.length}</span></header>
                        {#key JSON.stringify([filter, category, query])}
                            <div class="scrolling" bind:this={directory}>
                                {#each visible as group (group.name)}
                                    <h3 class="group-label">{group.name}</h3>
                                    {#each group.perms as p (p.name)}
                                        {@const tally = plan.counts[p.name]}
                                        <button class="entry" aria-pressed={focus?.name === p.name} onclick={() => inspect(p.name)}>
                                            <strong>{p.label ?? p.name}</strong>
                                            <span class="markers">{#if focus?.name === p.name}<Icon name="check" size={17} />{/if}</span>
                                            <span class="note">
                                                {tally.allowed} of {roles.length} roles allowed
                                                {#if tally.edited}<span class="unsaved"> · {tally.edited} unsaved</span>{/if}
                                            </span>
                                        </button>
                                    {/each}
                                {:else}{@render empty()}{/each}
                            </div>
                        {/key}
                    {/if}
                    <p class="hint">Default uses Everyone grants and any administrator access. A denial in any assigned role takes priority.</p>
                </aside>
            {/if}
            {#if !compact || !browsing}
                <section class="card rules" aria-label={byRole ? 'Role permissions' : 'Access by role'} aria-busy={refreshing}>
                    {#if compact}
                        <button class="minor back" onclick={() => browsing = true}><Icon name="left" size={14} />{byRole ? 'Choose role' : 'All permissions'}</button>
                    {/if}
                    {#if byRole}
                        <header class="rule-head">
                            <div class="summary">
                                <h2>{role.name}</h2>
                                {#if role.defaultRole}<span class="base">Automatic base role</span>
                                {:else if role.admin}<span class="base">Administrator</span>{/if}
                                {#if !role.editable}<span class="protected"><Icon name="lock" size={14} />{data.canEdit ? 'Protected role' : 'Read only'}</span>{/if}
                                <span class="totals">{role.allowed} allowed · {role.denied} denied</span>
                            </div>
                            {#if role.defaultRole}
                                <p>Qualifying {dept.short} employees receive this role automatically. A denial here overrides their other roles.</p>
                            {:else if role.admin}
                                <p>Administrator access applies by default unless a role denies the permission.</p>
                            {/if}
                            {@render filters()}
                        </header>
                        {#key JSON.stringify([role.id, filter, category, query])}
                            <div class="scrolling">
                                {#each visible as group (group.name)}
                                    <div class="section-title">
                                        <button class="fold" aria-expanded={!collapsed[group.name]} onclick={() => collapsed[group.name] = !collapsed[group.name]}>
                                            <Icon name={collapsed[group.name] ? 'right' : 'down'} size={14} />
                                            {group.name}<span>{group.perms.length}</span>
                                        </button>
                                        {#if role.editable && group.perms.length > 1}
                                            <select class="group-action" data-no-draft aria-label={'Group actions for ' + group.name}
                                                disabled={disabled} onchange={e => stageGroup(group, e.currentTarget)}>
                                                <option value="">Group actions</option>
                                                {#each Object.entries(labels) as [value, label]}
                                                    <option {value}>{value === 'inherit' ? 'Reset matches to ' + label : label + ' matching rules'}</option>
                                                {/each}
                                            </select>
                                        {/if}
                                    </div>
                                    {#if !collapsed[group.name]}
                                        <div class="rule-grid">
                                            {#each group.perms as p (p.name)}{@render rule(cellFor(role, p))}{/each}
                                        </div>
                                    {/if}
                                {:else}{@render empty()}{/each}
                            </div>
                        {/key}
                    {:else if focus}
                        <header class="rule-head">
                            <div class="summary">
                                <h2>{focus.label ?? focus.name}</h2>
                                <span class="totals">{plan.counts[focus.name].allowed} of {roles.length} roles allowed</span>
                            </div>
                            <p>{focus.description ?? focus.name}</p>
                        </header>
                        {#key focus.name}
                            <div class="scrolling">
                                <div class="rule-grid">
                                    {#each roles as r (r.id)}{@render rule(cellFor(r, focus))}{/each}
                                </div>
                            </div>
                        {/key}
                    {:else}{@render empty()}{/if}
                </section>
            {/if}
        </div>
        {#if count}
            <footer>
                <div class="summary" role="status">
                    <strong>{count} unsaved</strong>
                    {#if plan.blockers.length}<span class="unsaved">Review required</span>
                    {:else if changedRoles > 1}<span>Across {changedRoles} roles</span>{/if}
                </div>
                <Button variant="subtle" size="sm" disabled={disabled} onclick={discard}>Discard</Button>
                <Button size="sm" disabled={disabled} onclick={() => { saveError = ''; review = true }}>Review changes</Button>
            </footer>
        {/if}
    </div>
    {#if review && count}
        <PermissionReview {dept} {plan} busy={disabled} error={saveError} {undo} resolve={cell => choose(cell, cell.own)}
            close={() => review = false} {commit} />
    {:else if batch}
        <PermissionReview {dept} plan={batch.preview} {batch} busy={disabled} error="" {undo} close={() => batch = null}
            commit={() => { pending = batch.next; batch = null }} />
    {/if}
{/if}

<style>
    .access-panel, .directory, .rules {
        display: flex; flex-direction: column; min-width: 0; min-height: 0;
    }
    .access-panel { flex: 1; gap: 12px; }
    .layout {
        display: grid; flex: 1; min-height: 0; gap: 14px;
        grid-template-columns: clamp(268px, 24%, 350px) minmax(0, 1fr);
        grid-template-rows: minmax(0, 1fr);
    }
    .directory, .rules { overflow: hidden; }
    .rules { container: rules / inline-size; }
    .scrolling {
        min-height: 0; flex: 1; overflow-y: auto; overscroll-behavior: contain;
        scrollbar-gutter: stable;
    }
    .view-switch, .filters, .minor, .markers, .summary, .list-title, .protected, .section-title, .fold, .update, footer {
        display: flex; align-items: center; gap: 8px;
    }
    .view-switch {
        gap: 2px; padding: 3px; margin: 12px 12px 10px; border-radius: var(--radius);
        background: var(--well);
    }
    .view-switch button, .minor {
        display: inline-flex; align-items: center; justify-content: center; gap: 6px;
        min-height: 30px; padding: 4px 7px; color: var(--text-muted); font-size: 13px;
        font-weight: 600; border-radius: var(--radius-sm);
    }
    .view-switch button { flex: 1 0 auto; }
    .view-switch button:hover, .minor:hover, .entry:hover { color: var(--text); background: var(--card-hover); }
    .view-switch [aria-pressed='true'] { color: var(--text); background: var(--chosen); }
    .search-box, .directory .filters { padding: 0 12px; }
    .filters { flex-wrap: wrap; }
    .filters :global(.search-rights) { flex: 1 1 190px; min-width: 0; }
    select { min-width: 0; max-width: 100%; height: 36px; padding: 0 10px; font-size: 13px; }
    .filters select { flex: 0 1 auto; max-width: 190px; }
    .directory .filters :global(.search-rights) { flex-basis: 100%; }
    .directory .filters select { flex: 1 1 100px; max-width: none; }
    .list-title { justify-content: space-between; padding: 14px 16px 8px; }
    .list-title h2, .group-label { font-weight: 600; font-size: 14px; }
    .list-title span, .note, .hint, .summary span, .rule-head p, .update { font-size: 13px; color: var(--text-muted); }
    .entry {
        display: grid; grid-template-columns: minmax(0, 1fr) auto; width: calc(100% - 16px);
        align-items: center; gap: 3px 6px; margin: 0 4px 6px 12px; padding: 11px 13px;
        color: var(--text); background: var(--well); border-radius: var(--radius-sm);
        text-align: left; overflow-wrap: anywhere;
    }
    .entry strong { font-size: 14px; font-weight: 600; }
    .directory .scrolling:has(.group-label) .entry { scroll-margin-top: 40px; }
    .entry[aria-pressed='true'] {
        box-shadow: inset 3px 0 var(--accent-mark);
        background: color-mix(in srgb, var(--accent) 12%, var(--well));
    }
    .markers { grid-area: 1 / 2 / 3 / 3; color: var(--text-dim); }
    .entry[aria-pressed='true'] .markers { color: var(--accent-light); }
    .note { grid-column: 1; line-height: 1.35; }
    .hint { padding: 12px 16px; line-height: 1.45; border-top: 1px solid var(--line); }
    .rule-head { display: grid; gap: 10px; padding: 14px 16px; }
    .summary { gap: 5px 12px; flex-wrap: wrap; overflow-wrap: anywhere; }
    .summary h2 { font-size: 18px; line-height: 1.3; font-weight: 600; }
    .summary .base { color: var(--tone-amber); }
    .protected { gap: 5px; }
    .totals { margin-left: auto; }
    .rule-head p { line-height: 1.4; }
    .section-title, .group-label {
        position: sticky; top: 0; z-index: 1; background: var(--well);
        box-shadow: inset 0 1px var(--line);
    }
    .group-label { padding: 9px 16px; margin-bottom: 6px; }
    .section-title { padding-right: 12px; justify-content: space-between; }
    .fold {
        flex: 1; min-height: 40px; padding: 6px 0 6px 14px;
        text-align: left; font-size: 14px; font-weight: 600; overflow-wrap: anywhere;
    }
    .fold span { color: var(--text-dim); font-size: 13px; font-weight: 500; }
    .group-action { width: 132px; height: 28px; font-size: 13px; color: var(--text-muted); background: var(--card); }
    .fold:hover, .group-action:hover { color: var(--tone-amber); }
    .rule-grid { display: grid; grid-template-columns: minmax(0, 1fr); }
    @container rules (min-width: 924px) {
        .rule-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    }
    .empty {
        display: flex; flex-direction: column; align-items: center; gap: 10px;
        padding: 30px 12px; font-size: 14px; text-align: center; color: var(--text-muted);
    }
    .update { --tone: var(--tone-amber); justify-content: space-between; }
    .update button { padding: 4px; }
    .unsaved, .summary .unsaved, .update { color: var(--tone-amber); }
    footer { border-top: 1px solid var(--line); padding-top: 10px; font-size: 14px; }
    footer .summary { flex: 1; }
    .compact { gap: 8px; }
    .compact .layout { container: permission-layout / size; grid-template-columns: minmax(0, 1fr); min-height: 160px; }
    .back { align-self: flex-start; margin: 6px 6px 0; color: var(--tone-amber); }
    .compact .rule-head { padding: 6px 12px 10px; gap: 8px; }
    .compact .filters { gap: 6px; }
    .compact .filters :global(.search-rights) { flex-basis: 100%; height: 32px; }
    .compact .filters select { flex: 1 1 104px; max-width: none; height: 32px; }
    .compact .section-title { padding-right: 8px; gap: 4px; }
    .compact .fold { padding-left: 10px; gap: 6px; }
    .compact footer { flex: none; flex-wrap: wrap; gap: 6px; padding-top: 6px; }
    .compact .view-switch { flex-wrap: wrap; }

    /* On short screens, scroll the filters and rules together. Keep the draft actions outside. */
    @container permission-layout (max-height: 380px) {
        .compact .rules, .compact .directory { overflow-y: auto; }
        .compact .rules > *, .compact .directory > * { flex: none; }
        .compact .scrolling { overflow: visible; }
    }
</style>
