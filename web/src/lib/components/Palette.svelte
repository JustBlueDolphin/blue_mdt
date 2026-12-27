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
    import Modal from './Modal.svelte'

    let query = $state('')
    let records = $state.raw([])
    let index = $state(0)
    let busy = $state(false)
    let error = $state('')
    let tag = $state(null)
    let input = $state()
    let list = $state()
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

    $effect(() => { input?.focus() })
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
        ui.palette = false
        item.go()
    }

    function openTag(page) {
        const id = Number(tag.id)
        ui.palette = false
        open(page, page === 'reports' ? { tag: id } : { section: 'tags', tag: id })
    }

    async function onkeydown(event) {
        if (event.isComposing) return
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

{#if tag}
    <Modal title="Tag" width={460} draftKey={false} onclose={() => tag = null}>
        <h2 class="font-semibold wrap-anywhere">{tag.title}</h2>
        <p class="text-sm text-muted wrap-anywhere">{tag.subtitle || 'No description added.'}</p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => tag = null}>Back to search</Button>
            {#if getPage('reports')}
                <Button onclick={() => openTag('reports')}>View tagged reports</Button>
            {/if}
            {#if getPage('management') && can('tags.manage')}
                <Button variant="subtle" onclick={() => openTag('management')}>Manage tag</Button>
            {/if}
        {/snippet}
    </Modal>
{:else}
<Modal title="Search" width={600} onclose={() => (ui.palette = false)}>
    <input bind:this={input} bind:value={query} {onkeydown} maxlength="64" class="h-11 shrink-0 px-4 text-[15px]"
        aria-label="Search anything" placeholder="People, plates, reports, tags, applications or actions" />
    <div class="flex min-h-0 flex-1 flex-col gap-1 overflow-y-auto" bind:this={list}>
        {#each items as item, i (item.key)}
            {#if items[i - 1]?.group !== item.group}<p class="label px-1 pt-2">{item.group}</p>{/if}
            <button class="row shrink-0" class:sel={i === index} onclick={() => go(item)}>
                <Icon name={item.icon} size={16} />
                <span class="min-w-0 flex-1 truncate font-semibold">{item.title}</span>
                {#if item.subtitle}<span class="max-w-[45%] truncate text-xs text-muted">{item.subtitle}</span>{/if}
            </button>
        {:else}
            {#if !busy && !error}<p class="px-1 py-2 text-sm text-dim">{parsed.query ? 'Nothing found.' : 'Type a name, plate, id or page.'}</p>{/if}
        {/each}
    </div>
    <p class="text-xs text-muted" aria-live="polite">{error || (busy ? 'Searching…' : 'Start with @ for people, # for records or > for actions. Arrow keys choose, Enter opens.')}</p>
</Modal>
{/if}
