<script>
    import { tick } from 'svelte'
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { openRecord } from '../refs.js'
    import { getPage, navSections } from '../registry.js'
    import { open } from '../router.svelte.js'
    import { can, recordType, session } from '../session.svelte.js'
    import { ui } from '../ui.svelte.js'
    import { newAction, startNew } from '../actions.js'
    import { grouped, lookup, parseSearch } from '../search.js'
    import { tagById } from '../tags.svelte.js'
    import Icon from './Icon.svelte'
    let { onclose } = $props()

    let query = $state('')
    let records = $state.raw([])
    let index = $state(0)
    let busy = $state(false)
    let error = $state('')
    let tag = $state(null)
    let input = $state()
    let list = $state()
    let detail = $state()
    let enter = false
    const parsed = $derived(parseSearch(query))
    const local = $derived.by(() => {
        if (parsed.type || ['#', '@'].includes(parsed.prefix)) return []
        const term = parsed.query.toLowerCase()
        const options = []
        for (const page of navSections().flatMap(group => group.pages)) {
            const action = newAction(page.id)
            if (action && action.title.toLowerCase().includes(term)) options.push({
                key: 'new:' + page.id, title: action.title, group: 'Actions', icon: 'plus', go: () => startNew(action),
            })
            if (parsed.prefix !== '>' && term && page.title.toLowerCase().includes(term)) options.push({
                key: 'page:' + page.id, title: page.title, group: 'Pages', icon: page.icon, go: () => open(page.id),
            })
        }
        return options
    })
    const items = $derived(grouped([...local, ...records], parsed.query))

    $effect(() => {
        if (tag) detail?.querySelector('button')?.focus()
        else input?.focus()
    })

    function navigateSearch(event) {
        if (event.defaultPrevented || event.isComposing || ui.dialogs) return
        if (event.key === 'Escape' && tag) {
            event.preventDefault()
            tag = null
        } else if (event.key === 'Tab') {
            const host = input?.closest('.find-host')
            if (!host?.contains(event.target)) return
            const controls = [...host.querySelectorAll('input, button:enabled:not([tabindex="-1"])')]
            if (!event.shiftKey && event.target === controls.at(-1)) {
                event.preventDefault()
                input.focus()
            } else if (event.shiftKey && event.target === input) {
                event.preventDefault()
                controls.at(-1)?.focus()
            }
        }
    }
    $effect(() => {
        const generation = session.generation
        const term = parsed
        const people = !!getPage('person')
        const applications = !!getPage('applications')
        let cancelled = false
        records = []
        const pending = !!term.query && term.prefix !== '>' && session.mode === 'mdt'
        busy = pending
        error = ''
        tag = null
        index = 0
        enter = false
        if (!pending) return
        const timer = setTimeout(async () => {
            try {
                const found = await lookup(term, call, people, applications)
                if (cancelled || generation !== session.generation) return
                records = found.flatMap(row => {
                    if (row.type === 'application_form' && applications) return [{
                        ...row, key: 'form:' + row.id, group: 'Applications', icon: 'file',
                        go: () => open('applications', { form: Number(row.id) }),
                    }]
                    if (row.type === 'tag' && can('tags.view')) return [{
                        ...row, key: 'tag:' + row.id, group: 'Tags', icon: 'tag',
                        subtitle: tagById(Number(row.id))?.description ?? row.subtitle,
                    }]
                    const def = recordType(row.type)
                    if (!def?.route || !getPage(def.route.page) || (def.permission && !can(def.permission + '.view'))) return []
                    return [{
                        ...row, id: String(row.id), key: row.type + ':' + row.id, group: def.label, icon: def.icon,
                        go: () => openRecord(row.type, row.id),
                    }]
                })
            } catch (err) {
                if (!cancelled) error = errorText(err)
            } finally {
                if (!cancelled && generation === session.generation) {
                    busy = false
                    if (enter) go(items[0])
                }
            }
        }, 200)
        return () => { cancelled = true; clearTimeout(timer) }
    })

    function go(item) {
        if (!item) return
        if (item.type === 'tag') { tag = item; return }
        onclose()
        item.go()
    }

    function openTag(page) {
        const id = Number(tag.id)
        onclose()
        open(page, page === 'reports' ? { tag: id } : { section: 'tags', tag: id })
    }

    async function onkeydown(event) {
        if (event.isComposing) return
        if (tag) return
        if (event.key === 'Enter') {
            event.preventDefault()
            if (busy && !local.some(row => row.title.toLowerCase() === parsed.query.toLowerCase())) enter = true
            else go(items[index])
            return
        }
        if (!items.length || !['ArrowDown', 'ArrowUp'].includes(event.key)) return
        event.preventDefault()
        index = (index + (event.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length
        await tick()
        list?.querySelector('.sel')?.scrollIntoView({ block: 'nearest' })
    }
</script>

<svelte:window onkeydowncapture={navigateSearch} />
<div class="search-box">
    <Icon name="search" size={19} />
    <input bind:this={input} bind:value={query} {onkeydown} maxlength="64"
        aria-label="Search anything" autocomplete="off" spellcheck="false" data-no-draft
        role="combobox" aria-autocomplete="list" aria-expanded={!tag} aria-controls={tag ? undefined : 'search-results'}
        aria-activedescendant={!tag && items[index] ? 'search-option-' + index : undefined}
        placeholder="Search everything…" aria-describedby={tag ? undefined : 'search-hint'} />
    <button type="button" class="close-search" title="Close search (Esc)" aria-label="Close search" onclick={onclose}><Icon name="x" size={16}/></button>
</div>
<div class="search-dropdown">
    {#if tag}
        <div class="tag-detail" bind:this={detail}>
            <h2 class="font-semibold wrap-anywhere">{tag.title}</h2>
            <p class="text-sm text-muted wrap-anywhere">{tag.subtitle || 'No description added.'}</p>
            <div class="flex flex-wrap gap-2">
                <Button size="sm" variant="subtle" onclick={() => tag = null}>Back to search</Button>
                {#if getPage('reports')}
                    <Button size="sm" onclick={() => openTag('reports')}>View tagged reports</Button>
                {/if}
                {#if getPage('management') && can('tags.manage')}
                    <Button size="sm" variant="subtle" onclick={() => openTag('management')}>Manage tag</Button>
                {/if}
            </div>
        </div>
    {:else}
        <div id="search-results" role="listbox" aria-label="Search results" class="results" bind:this={list} aria-busy={busy}>
            {#each items as item, i (item.key)}
                {#if items[i - 1]?.group !== item.group}<p class="label px-2 pt-2">{item.group}</p>{/if}
                <button type="button" role="option" id={'search-option-' + i} aria-selected={i === index}
                    tabindex="-1" class="row shrink-0" class:sel={i === index} onclick={() => go(item)}>
                    <Icon name={item.icon} size={16} />
                    <span class="min-w-0 flex-1 truncate font-semibold">{item.title}</span>
                    {#if item.subtitle}<span class="max-w-[45%] truncate text-xs text-muted">{item.subtitle}</span>{/if}
                </button>
            {:else}
                {#if !busy && !error}<p class="px-2 py-2 text-sm text-muted">{parsed.query ? 'Nothing found.' : 'Type a name, plate, ID or page.'}</p>{/if}
            {/each}
        </div>
        <p id="search-hint" class="hint text-xs text-muted" aria-live="polite">
            {error || (busy ? 'Searching…' : '@ People   ·   # Records   ·   > Actions')}
            {#if !busy && !error && items.length}
                <span class="sr-only">{items.length} results. {items[index]?.title}. Arrow keys select, Enter opens.</span>
                <span class="key-help" aria-hidden="true">↑ ↓ Select   ·   Enter Open</span>
            {/if}
        </p>
    {/if}
</div>

<style>
    .search-box {
        display:flex; align-items:center; gap:11px; height:40px; padding:0 8px 0 12px;
        border-radius:6px; background:var(--well); color:var(--text-muted);
        box-shadow:inset 0 0 0 1.5px var(--accent-mark);
    }
    .search-box :global(svg) { flex:none; }
    .search-box input {
        min-width:0; flex:1; height:100%; padding:0; outline:0;
        background:none; box-shadow:none; border:none; color:var(--text); font-size:15px; font-weight:500;
    }
    .close-search { display:grid; place-items:center; height:28px; width:28px; border-radius:var(--radius-sm); }
    .close-search:hover { background:var(--card-hover); color:var(--text); }
    .search-dropdown {
        position:absolute; top:calc(100% + 7px); left:0; z-index:38;
        width:100%; max-height:min(545px,calc(100vh / var(--scale) - var(--bar-height) - 38px));
        background:var(--pop); color:var(--text); border:1px solid var(--border-strong);
        box-shadow:var(--frame); border-radius:var(--radius);
        display:flex; flex-direction:column; overflow:hidden; overscroll-behavior:contain;
    }
    .results, .tag-detail {
        min-height:0; display:flex; flex-direction:column; overflow-y:auto; padding:8px; gap:4px;
        overscroll-behavior:contain; scrollbar-width:thin;
    }
    .tag-detail { padding:15px; gap:12px; }
    .results .row { gap:10px; min-height:39px; padding:8px 10px; text-align:left; border-radius:var(--radius-sm); }
    .results .row.sel { background:var(--chosen); }
    .results .row.sel :global(svg) { color:var(--accent-light); }
    .hint { flex:none; padding:11px 15px; display:flex; gap:8px; justify-content:space-between; border-top:1px solid var(--line); white-space:pre-wrap; }
    :global(.narrow) .search-dropdown { width:calc(100% + 108px); left:-44px; }
    :global(.narrow) .key-help { display:none; }
    @media (max-width:570px) { .search-box { height:38px; } .search-box input { font-size:14px; } }
</style>
