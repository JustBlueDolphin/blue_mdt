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

    let { dept, version, draft, remember, showEveryone } = $props()
    let data = $state.raw(null)
    let pending = $state(untrack(() => ({ ...draft?.pending })))
    let wanted = $state(null)
    let permission = $state(null)
    let byRole = $state(true)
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
    let detail = $state(false)
    let request = 0

    const plan = $derived(data && previewAccess(data, pending))
    const role = $derived(plan?.roles.find(r => r.id === wanted) ?? plan?.roles.find(r => r.editable) ?? plan?.roles[0])
    const cellFor = (r, p) => plan.cells[keyOf(r.id, p.name)]
    const categories = $derived(plan ? groups(plan.permissions, '').map(g => g.name).sort() : [])
    const choices = [
        ['', 'All access'], ['allowed', 'Allowed'], ['unset', 'Not granted'], ['denied', 'Denied'],
        ['direct', 'Set here'], ['inherited', 'Inherited'], ['overridden', 'Overridden'], ['locked', 'Locked'], ['pending', 'Unsaved'],
    ]
    function matches(c) {
        if (!filter) return true
        if (filter === 'inherited') return !!c.source && c.source !== c.role.id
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
    const count = $derived(plan?.edits.length ?? 0)
    const other = $derived(new Set(plan?.impacts.filter(c => !c.change).map(c => c.role.id)).size)
    const disabled = $derived(busy || refreshing)
    $effect(() => { query; collapsed = {} })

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
        untrack(() => remember(dept.id, entries, locked))
    })
    $effect(() => {
        if (!count) review = false
    })

    function setMode(roleView) {
        byRole = roleView
        detail = false
        collapsed = {}
    }
    function inspect(name) {
        permission = name
        byRole = false
        detail = true
    }
    function jump(id, name) {
        if (id === 'everyone') return showEveryone()
        wanted = id
        setMode(true)
        if (name) { query = name; category = ''; filter = '' }
    }
    function clear() {
        query = filter = category = ''
        collapsed = {}
        detail = false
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
        if (disabled || !count || plan.blockers.length) return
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
        <select aria-label="Permission category" data-no-draft bind:value={category} onchange={() => { collapsed = {}; detail = false }}>
            <option value="">All categories</option>
            {#each categories as name}<option value={name}>{name}</option>{/each}
        </select>
        <select aria-label="Access filter" data-no-draft bind:value={filter} onchange={() => { collapsed = {}; detail = false }}>
            {#each choices as [value, label]}<option {value}>{label}</option>{/each}
        </select>
        {#if query || category || filter}<button class="minor" onclick={clear}>Clear filters</button>{/if}
    </div>
{/snippet}

{#snippet empty()}
    <div class="empty">
        <p>No permissions match these filters.</p>
        <Button size="sm" variant="subtle" onclick={clear}>Reset filters</Button>
    </div>
{/snippet}

{#snippet modes()}
    <nav aria-label="Permission views" class="modes">
        <button aria-pressed={byRole} onclick={() => setMode(true)}><Icon name="users" size={15} />By role</button>
        <button aria-pressed={!byRole} onclick={() => setMode(false)}><Icon name="lock" size={14} />By permission</button>
    </nav>
{/snippet}

{#if error}
    <p class="text-sm text-danger" role="alert">{error}</p><div><Button onclick={load}>Try again</Button></div>
{:else if !data}
    <p role="status" class="text-sm text-muted">Loading permissions…</p>
{:else if !role}
    <p class="text-sm text-muted">Create a department role to start assigning permissions.</p>
{:else}
    <div class="access-panel" class:docked={router.dock} class:rank-list={byRole} class:show-detail={detail && !byRole && focus}>
        <div class="tools">
            {@render modes()}
            {#if byRole}
                <select class="compact" aria-label="Select role" data-no-draft value={role.id} onchange={event => jump(Number(event.currentTarget.value))}>
                    {#each plan.roles as r (r.id)}<option value={r.id}>{r.name} · Rank {r.rank}{r.edited ? ' · ' + r.edited + ' unsaved' : ''}</option>{/each}
                </select>
            {/if}
            {#if !router.dock || byRole || !detail || !focus}{@render filters()}{/if}
            {#if !router.dock}<span class="match" role="status">{list.length} of {plan.permissions.length} permissions</span>{/if}
        </div>
        {#if notice}
            <div class="notice" role="status">{notice}<button aria-label="Dismiss update" onclick={() => notice = ''}><Icon name="x" size={15} /></button></div>
        {/if}
        <div class="layout">
            <aside class="card" aria-label={byRole ? 'Department roles' : 'Permission directory'}>
                {#if byRole}
                    <header><h2>Department roles</h2><span>{plan.roles.length}</span></header>
                    <div class="scrolling">
                        {#each plan.roles as r (r.id)}
                            <button class="entry" aria-pressed={r.id === role.id} onclick={() => jump(r.id)}>
                                <strong>{r.name}</strong>
                                {#if !r.editable}<Icon name="lock" size={14} />{:else if r.edited}<span class="unsaved">{r.edited} unsaved</span>{/if}
                                <span class="note">Rank {r.rank} · {r.allowed} allowed{r.admin ? ' · Admin' : ''}</span>
                            </button>
                        {/each}
                    </div>
                    <p class="hint">Higher ranks inherit lower ranks’ rules. A denial takes priority over an allowance.</p>
                {:else}
                    <header><h2>Permissions</h2><span>{list.length}</span></header>
                    {#key JSON.stringify([filter,category,query])}
                        <div class="scrolling">
                            {#each visible as group (group.name)}
                                <h3 class="label group-label">{group.name}</h3>
                                {#each group.perms as p (p.name)}
                                    {@const tally = plan.counts[p.name]}
                                    <button class="entry" aria-pressed={focus?.name === p.name} onclick={() => inspect(p.name)}>
                                        <strong>{p.label}</strong>
                                        {#if tally.edited}<span class="unsaved">{tally.edited} unsaved</span>{/if}
                                        <span class="note">{tally.allowed} of {plan.roles.length} roles allowed</span>
                                    </button>
                                {/each}
                            {:else}{@render empty()}{/each}
                        </div>
                    {/key}
                {/if}
            </aside>
            <section class="card rules" aria-label={byRole ? 'Role permissions' : 'Access by rank'} aria-busy={refreshing}>
                {#if byRole}
                    <header>
                        <h2>{role.name}</h2>
                        <span>{role.allowed} allowed · {role.denied} denied</span>
                        {#if !role.editable}<span class="protected"><Icon name="lock" size={14} />{data.canEdit ? 'Protected rank' : 'Read only'}</span>{/if}
                    </header>
                    {#key JSON.stringify([role.id,filter,category,query])}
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
                                            {#each Object.entries(labels) as [value, label]}<option {value}>{label} matching rules</option>{/each}
                                        </select>
                                    {/if}
                                </div>
                                {#if !collapsed[group.name]}
                                    {#each group.perms as p (p.name)}
                                        <PermissionRule cell={cellFor(role, p)} {byRole} busy={disabled} {choose} {inspect} {jump} {undo} />
                                    {/each}
                                {/if}
                            {:else}{@render empty()}{/each}
                        </div>
                    {/key}
                {:else if focus}
                    <header class="permission-title">
                        <button class="compact minor" onclick={() => detail = false}><Icon name="left" size={14} />All permissions</button>
                        <h2>{focus.label}</h2>
                        <span>{focus.name}</span>
                        <p>{focus.description}</p>
                    </header>
                    {#key focus.name}
                        <div class="scrolling">
                            {#each plan.roles as r (r.id)}
                                <PermissionRule cell={cellFor(r, focus)} {byRole} busy={disabled} {choose} {inspect} {jump} {undo} />
                            {/each}
                        </div>
                    {/key}
                {:else}{@render empty()}{/if}
            </section>
        </div>
        {#if count}
            <footer>
                <div class="summary" role="status">
                    <strong>{count} unsaved</strong>
                    {#if plan.blockers.length}<span class="unsaved">Review required</span>
                    {:else if other}<span>{other} other {other === 1 ? 'rank' : 'ranks'} affected</span>{/if}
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
    .access-panel, aside, .rules { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
    .access-panel { gap: 12px; flex: 1; }
    .tools, .filters, .modes, .fold, header, footer, .section-title, .notice, .summary, .protected {
        display: flex; align-items: center; gap: 10px;
    }
    .tools { flex-wrap: wrap; gap: 8px 14px; }
    .modes { padding: 3px; gap: 3px; background: var(--card); border-radius: var(--radius); }
    .modes button, .minor {
        display: inline-flex; align-items: center; gap: 7px; white-space: nowrap; font-size: 14px;
        font-weight: 500; color: var(--text-muted); padding: 0 12px; height: 32px; border-radius: var(--radius-sm);
    }
    .modes button:hover, .entry:hover, .minor:hover { background: var(--card-hover); color: var(--text); }
    [aria-pressed='true'], .modes button[aria-pressed='true'] { background: var(--chosen); color: var(--text); }
    .filters { min-width: 0; flex: 1; gap: 8px; flex-wrap: wrap; }
    .filters :global(.search-rights) { min-width: 168px; max-width: 400px; flex: 1; }
    select { min-width: 0; max-width: 180px; height: 36px; padding: 0 9px; font-size: 14px; background: var(--card); }
    .minor { padding: 0 7px; font-size: 13px; }
    .match, .hint, .note, header span, .summary span, .permission-title p { font-size: 13px; color: var(--text-muted); }
    .layout { display: grid; flex: 1; min-height: 0; grid-template-columns: minmax(230px, 22%) minmax(0, 1fr); grid-template-rows: minmax(0,1fr); gap: 14px; }
    aside, .rules { overflow: hidden; padding: 0; }
    .rules { container: rules / inline-size; }
    .scrolling { overflow-y: auto; min-height: 0; flex: 1; overscroll-behavior: contain; scrollbar-gutter: stable; }
    header { flex-wrap: wrap; padding: 13px 17px; min-height: 50px; border-bottom: 1px solid var(--line); gap: 4px 10px; overflow-wrap: anywhere; }
    h2 { font-size: 16px; font-weight: 600; }
    .permission-title p { flex-basis: 100%; font-size: 14px; }
    .protected { margin-left: auto; gap: 6px; }
    .entry {
        display: grid; width: calc(100% - 12px); margin: 5px 6px; grid-template-columns: minmax(0, 1fr) auto;
        align-items: center; gap: 3px 6px; border-radius: var(--radius-sm); padding: 10px 11px; text-align: left;
        overflow-wrap: anywhere; font-size: 14px;
    }
    .entry strong { font-size: 15px; font-weight: 600; }
    .entry :global(svg) { color: var(--text-dim); }
    .note { grid-column: 1 / -1; }
    .entry[aria-pressed='true'] .note { color: var(--text); }
    .unsaved, .summary .unsaved, .notice { color: var(--tone-amber); font-size: 13px; }
    .hint { padding: 13px 17px; line-height: 1.5; border-top: 1px solid var(--line); }
    .section-title, .group-label { position: sticky; top: 0; background: var(--well); z-index: 1; }
    .group-label { padding: 9px 16px; }
    .section-title { padding-right: 16px; justify-content: space-between; }
    .fold { flex: 1; min-height: 40px; padding: 7px 0 7px 15px; font-size: 14px; font-weight: 600; text-align: left; }
    .fold span { font-size: 13px; color: var(--text-dim); font-weight: 500; }
    .group-action { width: 130px; height: 28px; font-size: 13px; color: var(--text-muted); }
    .fold:hover, .group-action:hover { color: var(--tone-blue); }
    .empty { display: flex; flex-direction: column; align-items: center; gap: 12px; padding: 30px 12px; text-align: center; color: var(--text-muted); font-size: 14px; }
    .notice { justify-content: space-between; }
    .notice button { padding: 4px; }
    footer { border-top: 1px solid var(--line); padding-top: 10px; font-size: 14px; }
    .summary { flex: 1; flex-wrap: wrap; gap: 3px 12px; }
    .compact { display: none; }
    .docked { gap: 8px; }
    .docked .layout { display: flex; flex-direction: column; }
    .docked aside, .docked .rules { flex: 1; }
    .docked.rank-list aside, .docked:not(.rank-list):not(.show-detail) .rules, .docked.show-detail aside { display: none; }
    .docked .tools, .docked .filters { gap: 6px; }
    .docked .compact { display: inline-flex; }
    .docked select.compact { flex: 1; max-width: none; min-width: 140px; }
    .docked .filters { flex-basis: 100%; }
    .docked .filters :global(.search-rights) { min-width: min(180px,100%); max-width: none; height: 32px; }
    .docked select:not(.group-action) { flex: 1; max-width: none; height: 32px; font-size: 13px; }
    .docked .permission-title .compact { flex-basis: 100%; width: max-content; padding: 0; height: 24px; }
    .docked .section-title { padding-right: 9px; gap: 4px; }
    .docked .fold { padding-left: 9px; gap: 6px; }
    .docked .modes button { padding: 0 8px; }
    .docked header { padding: 9px 13px; min-height: 38px; }
    .docked footer { gap: 6px; padding-top: 7px; }
    @media (max-width: 1340px) { .match { display: none; } }
</style>
