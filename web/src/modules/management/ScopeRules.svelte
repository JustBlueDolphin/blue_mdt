<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { session } from '$lib/session.svelte.js'
    import { confirm } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import SearchInput from '$lib/components/SearchInput.svelte'
    import { mcall, explain, save } from './api.js'
    import { groups, recordGroups, limitNames } from './matrix.js'

    let { dept, mode, version, report } = $props()
    const global = $derived(mode === 'everyone')
    const types = $derived(Object.keys(recordGroups).filter(k => session.modules.includes(recordGroups[k].module)))
    let selectedType = $state(null)
    let selectedName = $state(null)
    const kind = $derived(types.includes(selectedType) ? selectedType : types[0])
    const group = $derived(recordGroups[kind])
    const category = $derived(group?.kinds[selectedName] ? selectedName : Object.keys(group?.kinds ?? {})[0])
    let data = $state.raw(null)
    let query = $state('')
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
    const roles = $derived((data?.roles ?? []).filter(r => !r.admin))
    const fields = $derived(global ? (data?.permissions ?? []).map(p => ({
        key: p.name, label: p.label || p.name, from: data.everyone?.[p.name] === true,
    })) : [
        { key: 'default', label: 'Department default', from: rule?.default ?? 'edit' },
        ...roles.map(r => ({ key: 'r' + r.id, label: r.name, from: rule?.roles?.['r' + r.id] ?? '' })),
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
        <div class="bar tools">
            <SearchInput bind:value={query} placeholder="Search permissions" class="permission-search" />
            <select aria-label="Permission group" bind:value={area} data-no-draft>
                <option value="">All groups</option>
                {#each areas as name}<option value={name}>{name}</option>{/each}
            </select>
            <button type="button" aria-pressed={onlyGranted} onclick={() => onlyGranted = !onlyGranted}>Granted only · {granted}</button>
        </div>
        <section class="card sheet">
            <header>
                <h2>Everyone</h2>
                <p>Grants apply to active staff in every department. Role denials and record restrictions still apply.</p>
                {#if !editable}<p>Only a server administrator can change these grants.</p>{/if}
            </header>
            <div class="scroll">
                {#each visible as g (g.name)}
                    <h3>{g.name}</h3>
                    {#each g.perms as p (p.name)}
                        <label class="row" class:edited={Object.hasOwn(pending, p.name)}>
                            <span><strong>{p.label || p.name}</strong><small>{p.description || p.name}</small></span>
                            <span class="check">
                                {#if Object.hasOwn(pending, p.name)}<small>Unsaved</small>{/if}
                                <input type="checkbox" data-no-draft disabled={locked} checked={values[p.name]}
                                    aria-label={'Grant ' + (p.label || p.name) + ' to everyone'}
                                    onchange={event => edit({ key: p.name, from: data.everyone?.[p.name] === true }, event.currentTarget.checked)} />
                            </span>
                        </label>
                    {/each}
                {:else}
                    <p class="empty">No permissions match these filters.</p>
                {/each}
            </div>
        </section>
    {:else}
        <div class="bar tools" role="group" aria-label="Record type">
            {#each types as type}
                <button type="button" aria-pressed={kind === type} disabled={busy} onclick={() => choose(type)}>{recordGroups[type].name}</button>
            {/each}
        </div>
        <div class="layout">
            <nav class="card scroll" aria-label={group.name + ' categories'}>
                {#each Object.entries(group.kinds) as [name, title]}
                    {@const saved = data.categories?.[kind]?.[name]}
                    <button type="button" aria-pressed={category === name} disabled={busy} onclick={() => choose(kind, name)}>
                        <span>{title}</span>
                        {#if saved}<small>{limitNames[saved.default]}{Object.keys(saved.roles ?? {}).length ? ' · exceptions' : ''}</small>{/if}
                    </button>
                {/each}
            </nav>
            <section class="card sheet">
                <header>
                    <h2>{group.name} · {group.kinds[category]}</h2>
                    <p>Limits apply to records owned by {dept.short}, including shared records. Role permissions and seals still apply.</p>
                    {#if !editable}<p>Only department administrators with permission to manage access can edit these limits.</p>{/if}
                </header>
                <div class="scroll">
                    {#each fields as f, index (f.key)}
                        {#if index === 1}<h3>Role exceptions</h3>{/if}
                        <label class="row" class:edited={Object.hasOwn(pending, f.key)}>
                            <span><strong>{f.label}</strong>
                                {#if index === 0}<small>Applies when no role has an exception.</small>
                                {:else if Object.hasOwn(pending, f.key)}<small>{f.from ? 'Previously ' + label(f.from) : 'Previously used the default'}</small>{/if}
                            </span>
                            <select aria-label={f.label} value={values[f.key]} data-no-draft disabled={locked} onchange={event => edit(f, event.currentTarget.value)}>
                                {#if index}<option value="">Use default · {limitNames[values.default]}</option>{/if}
                                {#each Object.entries(limitNames) as [value, name]}<option {value}>{name}</option>{/each}
                            </select>
                        </label>
                    {/each}
                    <p class="note">The most restrictive assigned exception wins. Department administrators retain access.</p>
                </div>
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
                <div class="row">
                    <span><strong>{f.label}</strong>{#if global}<small>{f.key}</small>{/if}</span>
                    <span>{label(f.from)} → {label(values[f.key])}</span>
                </div>
            {/each}
            {#snippet footer()}
                <Button variant="subtle" disabled={busy} onclick={() => review = false}>Keep editing</Button>
                <Button disabled={locked} onclick={commit}>{busy ? 'Saving…' : 'Save changes'}</Button>
            {/snippet}
        </Modal>
    {/if}
{/if}

<style>
    .bar, .row, .check { display: flex; align-items: center; gap: 8px 12px; }
    .bar { flex-wrap: wrap; }
    .bar > span:first-child { flex: 1 1 180px; }
    .alert { font-size: 14px; }
    .tools :global(.permission-search) { flex: 1; min-width: 165px; max-width: 420px; }
    button, select { border-radius: var(--radius-sm); background: var(--card); font-size: 14px; }
    button { text-align: left; color: var(--text-muted); padding: 8px 13px; font-weight: 500; }
    button:hover { background: var(--card-hover); color: var(--text); }
    button[aria-pressed="true"] { background: var(--chosen); color: var(--text); }
    select { height: 36px; max-width: 100%; padding: 0 9px; }
    .layout { display: grid; grid-template-columns: minmax(196px, 22%) minmax(0,1fr); gap: 14px; grid-template-rows: minmax(0,1fr); }
    .sheet, .layout, .scroll { min-height: 0; flex: 1; }
    .sheet { overflow: hidden; }
    .scroll { overflow-y: auto; overscroll-behavior: contain; scrollbar-gutter: stable; }
    nav { padding: 6px; gap: 2px; }
    nav button { flex: none; min-height: 42px; }
    header, .note, .empty { padding: 13px 18px; }
    header { border-bottom: 1px solid var(--line); }
    h2 { font-size: 16px; font-weight: 600; }
    h3 { padding: 10px 18px; font-size: 13px; font-weight: 600; background: var(--well); color: var(--text-muted); }
    p, small { display: block; font-size: 13px; color: var(--text-muted); margin-top: 3px; }
    .row { justify-content: space-between; font-size: 14px; padding: 11px 18px; overflow-wrap: anywhere; }
    .row + .row { border-top: 1px solid var(--line); }
    label.row:hover { background: var(--card-hover); }
    .row strong { font-weight: 500; }
    .row.edited { background: var(--chosen); }
    .row select { flex: 0 0 auto; width: 224px; background: var(--well); }
    input { width: 18px; height: 18px; }
    footer { padding: 0 2px; }
    :global(.narrow) .layout { display: flex; flex-direction: column; gap: 8px; flex: auto; }
    :global(.narrow) nav.scroll { flex: none; flex-direction: row; overflow-x: auto; scrollbar-gutter: auto; }
    :global(.narrow) .sheet { flex: auto; min-height: 235px; }
    :global(.narrow) .row { flex-wrap: wrap; padding: 9px 12px; }
    :global(.narrow) .row select { width: 100%; }
    :global(.narrow) .row > span:first-child { flex: 1; }
    :global(.narrow) .tools { gap: 5px; }
    :global(.narrow) .tools button { padding: 7px 9px; }
</style>
