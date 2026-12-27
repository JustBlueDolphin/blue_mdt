<script>
    // Department details, jobs, roles, sharing, tags and audit. Permissions has its own tab.
    // Every section reads its own data; this page holds the department list and the chosen department.
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { consumeIntent, open } from '$lib/router.svelte.js'
    import { onPush } from '$lib/api.js'
    import { throttledReload } from '$lib/reload.js'
    import { session } from '$lib/session.svelte.js'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import { explain, mcall } from './api.js'

    let { params = {}, tab } = $props()

    let overview = $state(null)
    let error = $state(null)
    // A link may open a department and section; after that the page keeps its own choice.
    let chosen = $state(untrack(() => params.department) ?? null)
    let section = $state(untrack(() => params.section) ?? 'departments')
    let focusedTag = $state(null)
    // Bumped on every management.changed push; sections reload when it moves.
    let version = $state(0)
    function select(next, department = null) {
        if (next === 'permissions') {
            open('permissions', { department: department ?? dept?.id })
            return
        }
        if (next) { section = next; focusedTag = null }
        if (department != null) chosen = department
    }

    $effect(() => {
        const link = consumeIntent(tab?.key)
        if (link) untrack(() => {
            select(link.section, link.department)
            if (link.section === 'tags') focusedTag = link.tag ?? null
        })
    })

    const SECTIONS = [
        { id: 'departments', label: 'Department', load: () => import('./Departments.svelte') },
        { id: 'roles', label: 'Roles', load: () => import('./Roles.svelte') },
        { id: 'permissions', label: 'Permissions' },
        { id: 'sharing', label: 'Sharing', load: () => import('./Sharing.svelte') },
        { id: 'tags', label: 'Tags', load: () => import('./Tags.svelte') },
        { id: 'audit', label: 'Audit log', load: () => import('./Audit.svelte'), show: (d) => d?.can.audit },
    ]

    async function load() {
        try {
            overview = await mcall('management.overview')
            error = null
        } catch (err) {
            error = explain(err)
        }
    }

    $effect(() => {
        load()
    })

    $effect(() => {
        const reload = throttledReload(() => {
            version++
            load()
        }, 400)
        const offs = [onPush('management.changed', reload), onPush('policy.changed', reload)]
        return () => {
            offs.forEach((off) => off())
            reload.cancel()
        }
    })

    const dept = $derived(overview?.departments.find((d) => d.id === chosen) ?? overview?.departments.find((d) => d.id === session.me?.primary) ?? overview?.departments[0])
    const sections = $derived(SECTIONS.filter((s) => !s.show || s.show(dept)))
    const current = $derived(sections.find((s) => s.id === section && s.load) ?? sections[0])
    const available = $derived(overview && (dept || overview.superadmin))
</script>

<div class="page" data-draft-scope={dept?.id} class:scroll={current.id === 'tags' || current.id === 'sharing'}>
    <header class="card head">
        <div class="min-w-0 flex-1">
            <h1>Management</h1>
            {#if dept}
                <div class="facts">
                    <Dept of={dept} />
                    <span class="wrap-anywhere">{dept.name}</span>
                </div>
            {/if}
        </div>
        {#if overview?.superadmin}<span class="label ml-auto">Super-admin</span>{/if}
        {#if available && !error}
            <nav class="flex w-full flex-wrap gap-3" aria-label="Management">
                <Chips options={sections.map((s) => ({ value: s.id, label: s.label }))} all={null} value={current.id} onchange={(v) => select(v)} />
                {#if overview.departments.length > 8}
                    <select aria-label="Select department" data-no-draft class="h-9 max-w-full min-w-0 px-2.5 text-sm"
                        value={dept?.id} onchange={event => select(null, Number(event.currentTarget.value))}>
                        {#each overview.departments as department (department.id)}
                            <option value={department.id}>{department.short} · {department.name}</option>
                        {/each}
                    </select>
                {:else if overview.departments.length > 1}
                    <Chips options={overview.departments.map((d) => ({ value: d.id, label: d.short }))} all={null} value={dept?.id} onchange={(v) => select(null, v)} />
                {/if}
            </nav>
        {/if}
    </header>

    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {:else if !overview}
        <p class="text-sm text-dim">Loading…</p>
    {:else if !available}
        <p class="text-sm text-dim">You don’t manage any departments.</p>
    {:else}
        {#key `${current.id}:${dept?.id}`}
            <LazyPage load={current.load} {overview} {dept} {version} owner={tab?.key} {focusedTag} clearTag={() => focusedTag = null} />
        {/key}
    {/if}
</div>
