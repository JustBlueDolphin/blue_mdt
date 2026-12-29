<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { session } from '$lib/session.svelte.js'
    import { confirm } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import { mcall, explain, save } from './api.js'
    import { groups, recordGroups, limitNames } from './matrix.js'

    let { dept, mode, version, everyoneFilter = '', report } = $props()
    const global = $derived(mode === 'everyone')
    const types = $derived(Object.keys(recordGroups).filter(k => session.modules.includes(recordGroups[k].module)))
    let selectedType = $state(null)
    let selectedName = $state(null)
    const kind = $derived(types.includes(selectedType) ? selectedType : types[0])
    const group = $derived(recordGroups[kind])
    const category = $derived(group?.kinds[selectedName] ? selectedName : Object.keys(group?.kinds ?? {})[0])
    let data = $state.raw(null)
    let query = $state(untrack(() => everyoneFilter))
    let area = $state('')
    let onlyGranted = $state(false)
    let pending = $state({})
    let busy = $state(false)
    let fetching = $state(false)
    let review = $state(false)
    let stale = $state(false)
    let error = $state('')
    let failure = $state('')
    let request = 0
    const editable = $derived(global ? data?.superadmin : data?.canEditCategories)
    const locked = $derived(!editable || busy || fetching || stale || !!error)
    const rule = $derived(data?.categories?.[kind]?.[category])
    const dormant = $derived((data?.roles ?? []).filter(r => r.admin && rule?.roles?.['r' + r.id]))
    const roles = $derived((data?.roles ?? []).filter(r => !r.admin)
        .sort((a, b) => Number(!!b.defaultRole) - Number(!!a.defaultRole) || a.name.localeCompare(b.name)))
    const fields = $derived(global ? (data?.permissions ?? []).map(p => ({
        key: p.name, label: p.label || p.name, from: data.everyone?.[p.name] === true,
    })) : [
        { key: 'default', label: 'Department default', from: rule?.default ?? 'edit' },
        ...roles.map(r => ({ key: 'r' + r.id, label: r.name, base: r.defaultRole, from: rule?.roles?.['r' + r.id] ?? '' })),
    ])
    const changes = $derived(fields.filter(f => Object.hasOwn(pending, f.key)))
    const values = $derived({ ...Object.fromEntries(fields.map(f => [f.key, f.from])), ...pending })
    const granted = $derived(global ? fields.filter(f => values[f.key]).length : 0)
    const areas = $derived(global ? groups(data?.permissions ?? [], '').map(g => g.name).sort() : [])
    const visible = $derived(global ? groups(data?.permissions ?? [], query)
        .filter(g => !area || area === g.name)
        .map(g => ({ name: g.name, perms: g.perms.filter(p => !onlyGranted || values[p.name]) }))
        .filter(g => g.perms.length) : [])
    const label = value => global ? (value ? 'Granted' : 'No grant') : (limitNames[value] ?? 'Use default')
    const subject = $derived(global ? 'Everyone' : dept.short + ' · ' + group?.name + ' · ' + group?.kinds[category])

    function clearFilters() { query = area = ''; onlyGranted = false }

    function edit(f, value) {
        if (locked) return
        if (f.from === value) delete pending[f.key]
        else pending[f.key] = value
        failure = ''
    }
    function reset() { pending = {}; review = false; failure = ''; stale = false }
    async function discard() {
        if (!changes.length) return true
        return confirm({ title: 'Discard unsaved changes?', body: 'Your edits to ' + subject + ' will be lost.',
            confirm: 'Discard changes', danger: true })
    }
    async function choose(type, name = null) {
        if (busy || (type === kind && (!name || name === category)) || !await discard()) return
        const refresh = stale
        reset()
        selectedType = type
        selectedName = name
        if (refresh) load()
    }
    async function reload() {
        if (!busy && await discard()) { reset(); load() }
    }
    async function load() {
        if (busy) return
        const id = ++request
        fetching = true
        try {
            const next = await mcall('management.matrix', { department: dept.id })
            if (id !== request) return
            error = ''
            // Never apply a draft to a changed rule, even when a push arrives during review.
            if (changes.length && next.revision !== data?.revision) {
                review = false
                stale = true
                return
            }
            data = next
        } catch (err) {
            if (id === request) { error = explain(err); review = false }
        } finally { if (id === request) fetching = false }
    }
    $effect(() => {
        version
        untrack(load)
        return () => { request++ }
    })
    $effect(() => {
        const count = changes.length, saving = busy
        untrack(() => report(count, saving))
    })
    async function commit() {
        if (locked || !changes.length || !review) return
        const payload = global ? { changes: { ...pending } } : {
            kind, category,
            rule: {
                default: values.default,
                roles: Object.fromEntries(fields.slice(1).filter(f => values[f.key]).map(f => [f.key, values[f.key]])),
            },
        }
        busy = true
        failure = ''
        const ok = await save('management.rules.save', {
            department: dept.id, revision: data.revision, scope: mode, ...payload,
        }, global ? 'Everyone updated' : 'Category access saved', err => {
            if (err?.code === 'stale') { stale = true; review = false }
            else failure = explain(err)
        })
        busy = false
        if (ok) { reset(); await load() }
    }
</script>

{#if error}
    <p class="text-sm text-danger" role="alert">{error}</p>
    <div><Button onclick={load}>Try again</Button></div>
{:else if !data}
    <p class="text-sm text-muted" role="status">Loading permissions…</p>
{:else if !global && !group}
    <p class="text-sm text-muted">Enable Records or Bulletins to set category access.</p>
{:else}
    {#if stale}
        <div class="bar alert" role="alert">
            <span>Permissions changed while you were editing. Reload the saved rules before making new changes.</span>
            <Button size="sm" onclick={reload}>Reload rules</Button>
        </div>
    {/if}
    {#if global}
        <section class="card sheet" aria-busy={fetching} aria-label="Everyone grants">
            <header>
                <div class="bar">
                    <h2>Everyone</h2>
                    <span class="count">{granted} of {fields.length} granted</span>
                </div>
                <p>Grants apply to active staff in every department. Role denials and record restrictions still apply.</p>
                {#if !editable}<p>Only a server administrator can change these grants.</p>{/if}
                <div class="bar tools">
                    <SearchInput bind:value={query} placeholder="Search permissions" class="permission-search" />
                    <select aria-label="Permission group" bind:value={area} data-no-draft>
                        <option value="">All groups</option>
                        {#each areas as name}<option value={name}>{name}</option>{/each}
                    </select>
                    <button type="button" aria-pressed={onlyGranted} onclick={() => onlyGranted = !onlyGranted}>Granted only</button>
                    {#if query || area || onlyGranted}
                        <button type="button" class="reset" onclick={clearFilters}>Clear filters</button>
                    {/if}
                </div>
            </header>
            {#key JSON.stringify([area, query, onlyGranted])}
                <div class="scroll">
                    {#each visible as g (g.name)}
                        <h3>{g.name}<span>{g.perms.length}</span></h3>
                        <div class="grant-grid">
                            {#each g.perms as p (p.name)}
                                <label class="line" class:edited={Object.hasOwn(pending, p.name)}>
                                    <input type="checkbox" data-no-draft disabled={locked} checked={values[p.name]}
                                        aria-label={'Grant ' + (p.label || p.name) + ' to everyone'}
                                        onchange={event => edit({ key: p.name, from: data.everyone?.[p.name] === true }, event.currentTarget.checked)} />
                                    <span>
                                        <strong>{p.label || p.name}</strong>
                                        {#if Object.hasOwn(pending, p.name)}<span class="update">Unsaved</span>{/if}
                                        <small>{p.description || p.name}</small>
                                    </span>
                                </label>
                            {/each}
                        </div>
                    {:else}
                        <div class="empty">
                            <p>No permissions match these filters.</p>
                            <Button size="sm" variant="subtle" onclick={clearFilters}>Reset filters</Button>
                        </div>
                    {/each}
                </div>
            {/key}
        </section>
    {:else}
        <div class="layout">
            <section class="card categories" aria-label="Category settings">
                <div class="types" role="group" aria-label="Record type">
                    {#each types as type}
                        <button type="button" aria-pressed={kind === type} disabled={busy} onclick={() => choose(type)}>{recordGroups[type].name}</button>
                    {/each}
                </div>
                <select aria-label="Record category" class="category-picker" value={category} data-no-draft disabled={busy}
                    onchange={event => { const next = event.currentTarget.value; event.currentTarget.value = category; choose(kind, next) }}>
                    {#each Object.entries(group.kinds) as [name, title]}
                        {@const saved = data.categories?.[kind]?.[name]}
                        <option value={name}>{title} · {limitNames[saved?.default ?? 'edit']}{Object.keys(saved?.roles ?? {}).length ? ' · exceptions' : ''}</option>
                    {/each}
                </select>
                <nav class="scroll" aria-label={group.name + ' categories'}>
                    {#each Object.entries(group.kinds) as [name, title]}
                        {@const saved = data.categories?.[kind]?.[name]}
                        <button type="button" aria-pressed={category === name} disabled={busy} onclick={() => choose(kind, name)}>
                            <span>{title}<small>{limitNames[saved?.default ?? 'edit']}{Object.keys(saved?.roles ?? {}).length ? ' · exceptions' : ''}</small></span>
                            {#if category === name}<Icon name="check" size={17} />{/if}
                        </button>
                    {/each}
                </nav>
            </section>
            <section class="card sheet" aria-busy={fetching} aria-label="Category access">
                <header>
                    <h2>{group.name} · {group.kinds[category]}</h2>
                    <p>These limits apply to records owned by {dept.short}, including shared records. Role permissions and seals still apply.</p>
                    {#if !editable}<p>Only department administrators who can manage access can edit these limits.</p>{/if}
                </header>
                {#key kind + '.' + category}
                    <div class="scroll">
                        {#each fields as f, index (f.key)}
                            {#if index === 1}<h3>Role exceptions<span>{roles.length}</span></h3>{/if}
                            <label class="line category" class:edited={Object.hasOwn(pending, f.key)}>
                                <span>
                                    <strong>{f.label}</strong>
                                    {#if f.base}<span class="base">Automatic base role</span>{/if}
                                    {#if index === 0}<small>Applies when no role has an exception.</small>{/if}
                                    {#if Object.hasOwn(pending, f.key)}<small class="update">Unsaved · Previously {label(f.from)}</small>{/if}
                                </span>
                                <select aria-label={f.label} value={values[f.key]} data-no-draft disabled={locked} onchange={event => edit(f, event.currentTarget.value)}>
                                    {#if index}<option value="">Use default · {limitNames[values.default]}</option>{/if}
                                    {#each Object.entries(limitNames) as [value, name]}<option {value}>{name}</option>{/each}
                                </select>
                            </label>
                        {/each}
                        <p class="note">The most restrictive assigned exception wins. Department administrators retain access.</p>
                        {@render savedExceptions()}
                    </div>
                {/key}
            </section>
        </div>
    {/if}
    {#if changes.length}
        <footer class="bar">
            <span class="text-sm" role="status">{changes.length} unsaved {changes.length === 1 ? 'change' : 'changes'}</span>
            <Button size="sm" variant="subtle" disabled={busy} onclick={reload}>Discard</Button>
            <Button size="sm" disabled={locked} onclick={() => review = true}>Review changes</Button>
        </footer>
    {/if}
    {#if review}
        <Modal title="Review changes" width={640} draftKey={false} onclose={() => { if (!busy) review = false }}>
            <h2>{subject}</h2>
            <p class="text-sm text-muted">
                {#if global}These grants apply to all active staff, including staff in future departments. Removing a grant leaves explicit role permissions in place.
                {:else}These limits affect existing and future records, including those shared outside {dept.short}.{/if}
            </p>
            {#if failure}<p class="text-sm text-danger" role="alert">{failure}</p>{/if}
            {#each changes as f (f.key)}
                <div class="line delta">
                    <span><strong>{f.label}</strong>{#if global}<small>{f.key}</small>{:else if f.base}<small>Automatic base role</small>{/if}</span>
                    <span>{label(f.from)} → {label(values[f.key])}</span>
                </div>
            {/each}
            {#if !global}{@render savedExceptions()}{/if}
            {#snippet footer()}
                <Button variant="subtle" disabled={busy} onclick={() => review = false}>Keep editing</Button>
                <Button disabled={locked} onclick={commit}>{busy ? 'Saving…' : 'Save changes'}</Button>
            {/snippet}
        </Modal>
    {/if}
{/if}

{#snippet savedExceptions()}
    {#if dormant.length}
        <div class="note wrap-anywhere">
            <p>These saved exceptions apply again if the role loses administrator access.</p>
            {#each dormant as role (role.id)}
                <p>{role.name} · {label(rule.roles['r' + role.id])}</p>
            {/each}
        </div>
    {/if}
{/snippet}

<style>
    .bar, .line, .types, nav button, h3 { display: flex; align-items: center; gap: 8px 12px; }
    .bar { flex-wrap: wrap; }
    .bar > span:first-child { flex: 1 1 180px; }
    .alert { font-size: 14px; color: var(--tone-amber); }
    .tools { margin-top: 12px; gap: 8px; }
    .tools :global(.permission-search) { min-width: min(180px, 100%); flex: 1 1 220px; max-width: 440px; }
    button { border-radius: var(--radius-sm); text-align: left; color: var(--text-muted); font-size: 13px; font-weight: 600; }
    button:hover:not(:disabled) { background: var(--card-hover); color: var(--text); }
    button[aria-pressed="true"] { background: var(--chosen); color: var(--text); }
    select, .tools button { height: 36px; max-width: 100%; padding: 0 10px; font-size: 13px; }
    .tools button:not(.reset) { box-shadow: inset 0 0 0 1px var(--line); }
    .layout {
        display: grid; min-width: 0; grid-template-columns: clamp(268px, 24%, 350px) minmax(0, 1fr);
        gap: 14px; grid-template-rows: minmax(0, 1fr);
    }
    .sheet, .layout, .scroll { min-height: 0; flex: 1; }
    .sheet, .categories { overflow: hidden; }
    .sheet { container: sheet / inline-size; }
    .scroll { overflow-y: auto; overscroll-behavior: contain; scrollbar-gutter: stable; }
    .types {
        flex-wrap: wrap; gap: 2px; padding: 3px; margin: 12px;
        background: var(--well); border-radius: var(--radius);
    }
    .types button { flex: 1 0 auto; min-height: 30px; padding: 4px 7px; text-align: center; }
    .category-picker { display: none; }
    nav { display: flex; flex-direction: column; gap: 6px; padding: 0 4px 12px 12px; }
    nav button {
        flex: none; justify-content: space-between; min-height: 42px; padding: 11px 13px;
        font-size: 14px; color: var(--text); background: var(--well);
    }
    nav button[aria-pressed="true"] {
        box-shadow: inset 3px 0 var(--accent-mark);
        background: color-mix(in srgb, var(--accent) 12%, var(--well));
    }
    nav button :global(svg) { flex: none; color: var(--accent-light); }
    header, .note, .empty { padding: 14px 16px; }
    header { border-bottom: 1px solid var(--line); }
    h2 { font-size: 18px; font-weight: 600; }
    h3 {
        position: sticky; top: 0; z-index: 1; padding: 10px 16px;
        font-size: 14px; font-weight: 600; background: var(--well);
    }
    p, small, .count, h3 span { font-size: 13px; font-weight: 400; color: var(--text-muted); line-height: 1.4; }
    p, small { display: block; margin-top: 3px; }
    .count { margin-left: auto; }
    .line { min-width: 0; padding: 10px 16px; border-top: 1px solid var(--line); font-size: 14px; overflow-wrap: anywhere; }
    .line > span:first-child { flex: 1; }
    label.line:hover, label.line:focus-within { background: var(--card-hover); }
    .line strong { font-weight: 600; }
    .line.edited { box-shadow: inset 3px 0 var(--tone-amber); }
    .base, .update { font-size: 13px; color: var(--tone-amber); }
    span.base, span.update { margin-left: 8px; }
    .line select { flex: 0 0 auto; width: 224px; }
    .grant-grid { display: grid; grid-template-columns: minmax(0, 1fr); }
    input { flex: none; width: 18px; height: 18px; accent-color: var(--accent-light); }
    .delta { flex-wrap: wrap; }
    .empty { text-align: center; }
    footer { border-top: 1px solid var(--line); padding-top: 10px; }
    @container sheet (min-width: 924px) {
        .grant-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
        .grant-grid .line:nth-child(even) { border-left: 1px solid var(--line); }
    }
    @container sheet (max-width: 440px) {
        .category { flex-direction: column; align-items: stretch; gap: 6px; }
        .line select { width: 100%; }
    }
    :global(.narrow) .layout { display: flex; flex-direction: column; gap: 8px; min-height: 352px; }
    :global(.narrow) .sheet { min-height: 250px; }
    :global(.narrow) .types { margin: 8px; }
    :global(.narrow) nav.scroll { display: none; }
    :global(.narrow) .category-picker { display: block; min-width: 0; margin: 0 8px 8px; }
    :global(.narrow) .line { padding: 9px 12px; }
    :global(.narrow) .tools { gap: 6px; }
    :global(.narrow) .tools button { padding: 4px 8px; }
    :global(.narrow) footer { padding-top: 6px; gap: 6px; }
    :global(.narrow) footer.bar > span:first-child { flex-basis: 100px; }
</style>
