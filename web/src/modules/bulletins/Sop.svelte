<script>
    // One SOP. Readers see the released version and acknowledge it. Editors also work on the draft in the
    // shared editor and release it as the next version; supervisors see who has and has not acknowledged.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, onPush } from '$lib/api.js'
    import { ago, dateTime } from '$lib/format.js'
    import { readingReceipt } from './seen.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { department } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import DocView from '$lib/components/DocView.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextArea from '$lib/components/TextArea.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { explain, labelOf, loadSopMeta } from './common.js'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')
    const loadSession = () => import('$lib/components/editor/session.svelte.js')

    let { params = {}, tab } = $props()

    let sop = $state(null)
    let meta = $state(null)
    let error = $state(null)
    let view = $state('current')
    let shown = $state(null)
    let shownError = $state(null)
    let acks = $state(null)
    let acksError = $state(null)
    let pendingPage = $state(1)
    let ackedPage = $state(1)
    const ACKS_PER_PAGE = 50
    let versions = $state(null)
    let versionsError = $state(null)
    let versionsPage = $state(1)
    const VERSIONS_PER_PAGE = 20
    let form = $state(null)
    let releasing = $state(null)
    let busy = $state(false)

    $effect(() => !error && view === 'current' && shown && shown.version === sop?.version
        ? readingReceipt(tab.key, 'sop', sop.id, shown.version) : undefined)

    async function load() {
        try {
            const [row, m] = await Promise.all([call('bulletins.sops.get', { id: params.id }), loadSopMeta()])
            sop = row
            meta = m
            form = { title: row.title, code: row.code ?? '', category: row.category, requireAck: row.requireAck }
            error = null
            setTitle(tab.key, row.title, `${row.code || 'SOP'} - ${row.version ? 'Version ' + row.version : 'Draft'}`)
            if ((view === 'draft' && !row.can.edit) || (view === 'acks' && !row.can.acks)) view = 'current'
            if (view === 'current' && row.version === 0) view = row.can.edit ? 'draft' : 'current'
        } catch (err) {
            error = explain(err)
        }
    }

    // The version last asked for (not state: the effect below must not rerun when it loads).
    let requested = null

    async function showVersion(version) {
        requested = version
        shown = null
        shownError = null
        try {
            const result = await call('bulletins.sops.version', { id: params.id, version })
            if (requested === version) shown = result
        } catch (err) {
            if (requested === version) shownError = explain(err)
        }
    }

    async function loadAcks() {
        try {
            acks = await call('bulletins.sops.acks', { id: params.id, perPage: ACKS_PER_PAGE, pendingPage, ackedPage })
            acksError = null
        } catch (err) {
            acksError = explain(err)
        }
    }

    async function loadVersions() {
        try {
            versions = await call('bulletins.sops.versions', { id: params.id, page: versionsPage, perPage: VERSIONS_PER_PAGE })
            versionsError = null
        } catch (err) {
            versionsError = explain(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })

    // The version on screen: the current one, or the one picked in History.
    let picked = $state(null)
    $effect(() => {
        if (!sop) return
        const version = view === 'history' ? picked : view === 'current' ? sop.version : null
        if (version && version !== requested) showVersion(version)
    })

    $effect(() => {
        pendingPage
        ackedPage
        if (view === 'acks' && sop?.can.acks) loadAcks()
    })

    $effect(() => {
        versionsPage
        sop?.version
        if (view === 'history' && sop) loadVersions()
    })

    $effect(() => {
        const offs = [
            onPush('bulletins.sopsChanged', (data) => {
                if (data?.id !== params.id) return
                if (data.deleted) error = 'This SOP was deleted.'
                else if (!busy) load()
            }),
            onPush('bulletins.sopsAcked', (data) => data?.id === params.id && view === 'acks' && loadAcks()),
            onPush('policy.changed', () => load()),
        ]
        return () => offs.forEach((off) => off())
    })

    const dept = $derived(sop && department(sop.department))
    const dirty = $derived(sop && form && (form.title !== sop.title || form.code !== (sop.code ?? '') || form.category !== sop.category || form.requireAck !== sop.requireAck))
    const views = $derived(sop ? [
        { value: 'current', label: sop.version ? `Version ${sop.version}` : 'Released' },
        ...(sop.can.edit ? [{ value: 'draft', label: 'Draft' }] : []),
        { value: 'history', label: 'Versions' },
        ...(sop.can.acks ? [{ value: 'acks', label: 'Acknowledgements' }] : []),
    ] : [])

    function switchView(next) {
        if (next === 'history' && !picked) picked = sop.version || null
        view = next
    }

        async function acknowledge() {
        busy = true
        try {
            const { acknowledgedAt } = await call('bulletins.sops.acknowledge', { id: sop.id, version: sop.version })
            sop.acknowledgedAt = acknowledgedAt
            toast(`Version ${sop.version} acknowledged`, 'success')
        } catch (err) {
            toast(explain(err), 'error')
            if (err?.code === 'version_changed') load()
        } finally {
            busy = false
        }
    }

    async function saveDetails() {
        busy = true
        try {
            await call('bulletins.sops.update', { id: sop.id, ...form, title: form.title.trim(), code: form.code.trim() })
            toast('Saved', 'success')
            await load()
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }

    // Sends the edits this client has not delivered yet, when the draft is open here. The server saves every
    // open draft room before it releases; this makes sure the last keystrokes reached the room first.
    async function flushDraft() {
        if (view !== 'draft') return
        try {
            const { openSession } = await loadSession()
            const { session: doc, release: letGo } = openSession('sop.body', sop.id, `${tab.key}:release`)
            try {
                await doc.flush()
            } finally {
                letGo()
            }
        } catch {
            // The release still goes ahead with what the room holds.
        }
    }

    async function release() {
        busy = true
        try {
            const note = releasing.note.trim()
            await flushDraft()
            const { version } = await call('bulletins.sops.release', { id: sop.id, note })
            releasing = null
            toast(`Version ${version} released`, 'success')
            view = 'current'
            await load()
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }

    async function remove() {
        if (!(await confirm({ title: 'Delete this SOP?', body: 'Every version and acknowledgement goes with it.', confirm: 'Delete', danger: true }))) return
        busy = true
        try {
            await call('bulletins.sops.delete', { id: sop.id })
            toast('SOP deleted', 'success')
            close(tab.key)
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }
</script>

{#snippet retry(message, again)}
    <p class="text-sm text-danger" role="alert">{message}</p>
    <div><Button variant="subtle" onclick={again}>Try again</Button></div>
{/snippet}

{#snippet documentVersion(version)}
    {#if !version}
        <p class="text-sm text-dim">No version has been released yet.</p>
    {:else if shownError}
        {@render retry(shownError, () => showVersion(version))}
    {:else if shown?.version !== version}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <div class="min-h-0 flex-1 overflow-y-auto">
            {#if shown.note}
                <div class="part">
                    <p class="label">Release note</p>
                    <p class="mt-1 text-sm wrap-anywhere">{shown.note}</p>
                </div>
            {/if}
            <DocView class="part max-w-[78ch]" html={shown.html} empty="This version is empty." />
        </div>
    {/if}
{/snippet}

<div class="page">
    {#if error}
        {@render retry(error, load)}
    {:else if !sop}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1 basis-64">
                <h1 class="wrap-anywhere">{sop.title}</h1>
                <div class="facts">
                    {#if !sop.version}
                        <Badge status={{ label: 'Unreleased draft', tone: 'grey' }} />
                    {:else if sop.requireAck && !sop.acknowledgedAt}
                        <Badge status={{ label: 'To acknowledge', tone: 'amber' }} />
                    {:else if sop.requireAck}
                        <Badge status={{ label: `Acknowledged ${dateTime(sop.acknowledgedAt)}`, tone: 'green' }} />
                    {/if}
                    <Visibility value={sop.visibility} />
                    {#if sop.code}<span>{sop.code}</span>{/if}
                    <span>{labelOf(meta?.sopCategories, sop.category)}</span>
                    <Dept of={dept} />
                    {#if sop.version}<span>Version {sop.version} released by {sop.releasedName ?? 'Unknown'}, {ago(sop.releasedAt)}</span>{/if}
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                {#if sop.can.delete}<Button variant="danger" disabled={busy} onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
                {#if sop.can.release}
                    <Button variant={view === 'draft' ? 'filled' : 'subtle'} disabled={busy} onclick={() => (releasing = { note: '' })}>Release version {sop.version + 1}</Button>
                {/if}
                {#if view === 'current' && sop.version > 0 && sop.requireAck && !sop.acknowledgedAt}
                    <Button disabled={busy || shown?.version !== sop.version} onclick={acknowledge}><Icon name="check" size={16} /> I have read version {sop.version}</Button>
                {/if}
            </div>
            <nav class="flex w-full" aria-label="Procedure sections">
                <Chips options={views} value={view} all={null} onchange={switchView} />
            </nav>
        </header>

        <div class="cols">
            {#if view === 'acks' && sop.can.acks}
                {#if acksError || !acks || !acks.version}
                    <div class="wide">
                        <Card title="Acknowledgements">
                            {#if acksError}
                                {@render retry(acksError, loadAcks)}
                            {:else if !acks}
                                <p class="text-sm text-dim">Loading…</p>
                            {:else}
                                <p class="text-sm text-dim">No version has been released yet.</p>
                            {/if}
                        </Card>
                    </div>
                {:else}
                    <div>
                        <Card title="Still to acknowledge" count={`${acks.pending.total} of ${acks.members}`}>
                            {#each acks.pending.rows as person (person.citizenid)}
                                <button class="row" onclick={() => open('officer', { citizenid: person.citizenid })}>
                                    <span class="min-w-0 flex-1 text-sm font-semibold wrap-anywhere">
                                        {#if person.callsign}<span class="text-accent-light">{person.callsign}</span>{/if}
                                        {person.name ?? person.citizenid}
                                    </span>
                                </button>
                            {:else}
                                <p class="text-sm text-dim">Everyone has acknowledged version {acks.version}.</p>
                            {/each}
                            {#if acks.pending.total > ACKS_PER_PAGE}
                                <Pagination page={pendingPage} perPage={ACKS_PER_PAGE} total={acks.pending.total} onchange={(n) => (pendingPage = n)} />
                            {/if}
                        </Card>
                    </div>
                    <div>
                        <Card title="Acknowledged" count={acks.acknowledged.total}>
                            {#each acks.acknowledged.rows as person (person.citizenid)}
                                <button class="row" onclick={() => open('officer', { citizenid: person.citizenid })}>
                                    <span class="min-w-0 flex-1 text-sm font-semibold wrap-anywhere">{person.name ?? person.citizenid}</span>
                                    {#if person.member === false}<span class="text-[13px] text-dim">Left department</span>{/if}
                                    <span class="text-[13px] text-muted" title={dateTime(person.at)}>{ago(person.at)}</span>
                                </button>
                            {:else}
                                <p class="text-sm text-dim">Nobody has acknowledged version {acks.version} yet.</p>
                            {/each}
                            {#if acks.acknowledged.total > ACKS_PER_PAGE}
                                <Pagination page={ackedPage} perPage={ACKS_PER_PAGE} total={acks.acknowledged.total} onchange={(n) => (ackedPage = n)} />
                            {/if}
                        </Card>
                    </div>
                {/if}
            {:else}
                <div class="wide">
                    {#if view === 'draft' && sop.can.edit}
                        <Card title="Draft" class="fill">
                            <p class="text-[13px] text-muted">Only editors can see this draft. Readers see the last released version.</p>
                            <LazyPage load={loadEditor} owner={tab.key} doc="sop.body" id={sop.id} minHeight={180} class="flex-1"
                                placeholder="Write the procedure. @ names a person, # links a record." />
                        </Card>
                    {:else if view === 'history'}
                        {#key picked}
                            <Card title={picked ? `Version ${picked}` : 'Procedure'} class="fill">
                                {@render documentVersion(picked)}
                            </Card>
                        {/key}
                    {:else}
                        <Card title="Procedure" class="fill">
                            {@render documentVersion(sop.version)}
                        </Card>
                    {/if}
                </div>
            {/if}
            <div>
                {#if view === 'draft' && sop.can.edit}
                    <Card title="Details">
                        {#snippet actions()}<Button size="sm" disabled={!dirty || busy || !form.title.trim()} onclick={saveDetails}>Save</Button>{/snippet}
                        <TextField label="Title" bind:value={form.title} maxlength={120} />
                        <div class="grid grid-cols-2 gap-3">
                            <TextField label="Code" bind:value={form.code} maxlength={24} />
                            <Select label="Category" bind:value={form.category} options={meta?.sopCategories ?? []} />
                        </div>
                        <label class="row text-sm">
                            <span class="flex-1">Require acknowledgement for every version</span>
                            <Toggle checked={form.requireAck} onchange={(v) => (form.requireAck = v)} />
                        </label>
                    </Card>
                {:else if view === 'history'}
                    <Card title="Released versions" count={versions?.total ?? null}>
                        {#if versionsError}
                            {@render retry(versionsError, loadVersions)}
                        {:else if !versions}
                            <p class="text-sm text-dim">Loading…</p>
                        {:else}
                            {#each versions.rows as version (version.version)}
                                <button class="row" aria-pressed={picked === version.version} onclick={() => (picked = version.version)}>
                                    <span class="min-w-0 flex-1">
                                        <span class="text-sm font-semibold">Version {version.version}</span>
                                        <span class="sub"><span>{version.releasedName ?? 'Unknown'}</span><span>{dateTime(version.at)}</span></span>
                                        {#if version.note}<span class="block truncate text-[13px] text-muted">{version.note}</span>{/if}
                                    </span>
                                    {#if picked === version.version}<Badge status={{ label: 'Viewing', tone: 'blue' }} />{/if}
                                </button>
                            {:else}
                                <p class="text-sm text-dim">No versions released yet.</p>
                            {/each}
                            {#if versions.total > VERSIONS_PER_PAGE}
                                <Pagination page={versionsPage} perPage={VERSIONS_PER_PAGE} total={versions.total} onchange={(n) => (versionsPage = n)} />
                            {/if}
                        {/if}
                    </Card>
                {/if}
                <RecordTools type="sop" id={sop.id} bind:tags={sop.tags} canEdit={sop.can.access} />
                <Backlinks type="sop" id={sop.id} />
            </div>
        </div>
    {/if}
</div>

{#if releasing}
    <Modal title="Release version {sop.version + 1}" width={520} onclose={() => (releasing = null)}>
        <p class="text-sm text-muted">The current draft will become version {sop.version + 1}.{sop.requireAck ? ' Every member must acknowledge this version. Online members who can read it will be notified.' : ''}</p>
        <TextArea label="Release note" bind:value={releasing.note} maxlength={255} rows={3} placeholder="What changed?" />
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (releasing = null)}>Cancel</Button>
            <Button disabled={busy} onclick={release}>Release</Button>
        {/snippet}
    </Modal>
{/if}
