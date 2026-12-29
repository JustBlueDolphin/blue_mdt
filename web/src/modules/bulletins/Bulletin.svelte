<script>
    // One bulletin: details, pin and expiry, the text in the shared editor, tags and access, and backlinks.
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, onPush } from '$lib/api.js'
    import { ago, date } from '$lib/format.js'
    import { readingReceipt } from './seen.js'
    import { close, setTitle } from '$lib/router.svelte.js'
    import { department } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { dateInput, explain, fromDateInput, labelOf, loadMeta } from './common.js'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    let post = $state(null)
    let meta = $state(null)
    let error = $state(null)
    let form = $state({ title: '', category: 'general', expires: '' })
    let busy = $state(false)

    $effect(() => !error && post ? readingReceipt(tab.key, 'bulletin', post.id, post.updatedAt ?? post.at) : undefined)

    async function load() {
        try {
            const [row, m] = await Promise.all([call('bulletins.get', { id: params.id }), loadMeta()])
            post = row
            meta = m
            form = { title: row.title, category: row.category, expires: dateInput(row.expiresAt) }
            error = null
            setTitle(tab.key, row.title, `Bulletin - ${labelOf(m.bulletinCategories, row.category)}`)
        } catch (err) {
            error = explain(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })

    $effect(() => {
        const offs = [
            onPush('bulletins.changed', (data) => {
                if (data?.id !== params.id) return
                if (data.deleted) error = 'This bulletin was deleted.'
                else if (!busy) load()
            }),
            onPush('policy.changed', () => load()),
        ]
        return () => offs.forEach((off) => off())
    })

    const dirty = $derived(post && (form.title !== post.title || form.category !== post.category || form.expires !== dateInput(post.expiresAt)))
    const dept = $derived(post && department(post.department))

    async function run(name, data, done) {
        busy = true
        try {
            await call(name, data)
            if (done) toast(done, 'success')
            await load()
            return true
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }

    const saveDetails = () => run('bulletins.update', { id: post.id, title: form.title.trim(), category: form.category, expiresAt: fromDateInput(form.expires) }, 'Saved')
    const pin = (pinned) => run('bulletins.pin', { id: post.id, pinned }, pinned ? 'Pinned' : 'Unpinned')

    async function remove() {
        if (!(await confirm({ title: 'Delete this bulletin?', body: post.title, confirm: 'Delete', danger: true }))) return
        busy = true
        try {
            await call('bulletins.delete', { id: post.id })
            toast('Bulletin deleted', 'success')
            close(tab.key)
        } catch (err) {
            toast(explain(err), 'error')
        } finally {
            busy = false
        }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {:else if !post}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1 basis-64">
                <h1 class="wrap-anywhere">{post.title}</h1>
                <div class="facts">
                    {#if post.pinned}<Badge status={{ label: 'Pinned', tone: 'amber' }} />{/if}
                    <Visibility value={post.visibility} />
                    <span>{labelOf(meta?.bulletinCategories, post.category)}</span>
                    <Dept of={dept} />
                    <span>By {post.authorName ?? 'Unknown'}, {ago(post.at)}</span>
                    {#if post.expiresAt}
                        <span class:text-danger={post.expired}>{post.expired ? 'Expired' : 'Until'} {date(post.expiresAt)}</span>
                    {/if}
                </div>
            </div>
            {#if post.can.pin || post.can.delete}
                <div class="flex flex-wrap items-center gap-3">
                    {#if post.can.pin}
                        <label class="label flex items-center gap-2">Pin to board <Toggle checked={post.pinned} onchange={(v) => !busy && pin(v)} /></label>
                    {/if}
                    {#if post.can.delete}<Button variant="danger" disabled={busy} onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
                </div>
            {/if}
        </header>

        <div class="cols">
            <div class="wide">
                <Card title="Bulletin" class="fill">
                    <LazyPage load={loadEditor} owner={tab.key} doc="bulletin.body" id={post.id} minHeight={220} class="flex-1"
                        readonly={!post.can.edit} placeholder="Write the bulletin. @ names a person, # links a record." />
                </Card>
            </div>
            <div>
                {#if post.can.edit}
                    <Card title="Details">
                        {#snippet actions()}<Button size="sm" disabled={!dirty || busy || !form.title.trim()} onclick={saveDetails}>Save</Button>{/snippet}
                        <TextField label="Title" bind:value={form.title} maxlength={120} />
                        <div class="grid grid-cols-2 gap-3">
                            <Select label="Category" bind:value={form.category} options={meta?.bulletinCategories ?? []} />
                            <TextField label="Expires" type="date" bind:value={form.expires} />
                        </div>
                    </Card>
                {/if}
                <RecordTools type="bulletin" id={post.id} bind:tags={post.tags} canEdit={post.can.access} />
                <Backlinks type="bulletin" id={post.id} />
            </div>
        </div>
    {/if}
</div>
