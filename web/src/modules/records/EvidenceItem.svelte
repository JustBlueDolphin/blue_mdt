<script>
    import { Button } from '$kit'
    import { call, errorText } from '$lib/api.js'
    import { dateTime, toLocalInput } from '$lib/format.js'
    import { close, setTitle } from '$lib/router.svelte.js'
    import { autosave } from '$lib/autosave.js'
    import { recordDetails } from '$lib/details.svelte.js'
    import SaveState from '$lib/components/SaveState.svelte'
    import { can } from '$lib/session.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import Revisions from '$lib/components/Revisions.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Gallery from './Gallery.svelte'
    import Linked from './Linked.svelte'
    import Transfer from './Transfer.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { CASE_STATUS, CUSTODY_ACTIONS, EVIDENCE_KINDS, EVIDENCE_STATUS, evidenceKindOptions, fromLocalInput, recordError, REPORT_STATUS, watchRecords } from './common.js'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    let item = $state(null)
    let error = $state(null)
    // A push may replace item behind an open dialog. Only an explicit review
    // advances the holder and step the officer is about to confirm.
    let transferring = $state.raw(null)
    let notesHistory = $state(false)
    let loadingOlder = $state(false)

    const fail = (err) => toast(recordError(err) ?? errorText(err), 'error')

    const details = recordDetails((id, edits) => {
        if ('when' in edits) {
            edits = { ...edits, collected: fromLocalInput(edits.when) }
            delete edits.when
        }
        return call('records.evidence.update', { id, ...edits })
    }, load, fail)
    const form = $derived(details.state.form)
    let request = 0
    async function load(checkPhoto = false) {
        const ticket = ++request
        try {
            const next = await call('records.evidence.get', { id: params.id })
            if (ticket !== request) return
            details.accept(next.id, { title: next.title, kind: next.kind, serial: next.serial ?? '', location: next.location ?? '', when: toLocalInput(next.collected) }, next.can.edit)
            item = next
            error = null
            setTitle(tab.key, next.title, `#${next.number} - Evidence`)
            return next
        } catch (err) {
            if (checkPhoto === true) throw err
            if (ticket === request) error = errorText(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => watchRecords('evidence', load, () => params.id))

    async function refreshCustody() {
        const next = await load(true)
        if (!next || next.id !== transferring?.id) throw 'stale'
        transferring = next
    }

    async function run(name, data) {
        try {
            if (await call(name, { id: item.id, ...data }) === false) return false
            await load()
            return true
        } catch (err) {
            fail(err)
            return false
        }
    }
    const link = (type, record, linked = true) => run('records.evidence.link', { type, recordId: record.id, linked })

    async function remove() {
        if (!(await confirm({ title: `Delete evidence #${item.number}?`, body: 'Only for entries logged by mistake. The chain of custody is kept in the database.', confirm: 'Delete', danger: true }))) return
        try {
            await call('records.evidence.delete', { id: item.id })
            toast('Evidence deleted', 'success')
            close(tab.key)
        } catch (err) {
            fail(err)
        }
    }

    const describe = (type, name) => (name ? `${name}${type === 'locker' ? ' (locker)' : ''}` : '—')

    // The newest page of the chain comes with the item; older steps load by cursor, never capped.
    async function loadOlder() {
        loadingOlder = true
        try {
            const older = await call('records.evidence.custody', { id: item.id, before: item.custody[0].id })
            item.custody = [...older.rows, ...item.custody]
            item.custodyMore = older.more
        } catch (err) {
            fail(err)
        } finally {
            loadingOlder = false
        }
    }
    const firstStep = $derived(item ? (item.custodyTotal ?? item.custody.length) - item.custody.length + 1 : 1)
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error} <button class="underline" onclick={load}>Try again</button></p>
    {:else if !item}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1">
                <h1 class="truncate" title={item.title}>{item.title}</h1>
                <div class="facts">
                    <Badge status={EVIDENCE_STATUS[item.status]} />
                    <Visibility value={item.visibility} />
                    <span>Evidence #{item.number}</span>
                    <span>{EVIDENCE_KINDS[item.kind] ?? item.kind}</span>
                    <Dept of={item.department} />
                    {#if item.holderName}<span class="flex items-center gap-1.5"><Icon name={item.holderType === 'locker' ? 'lock' : 'badge'} size={14} /> {item.holderName}</span>{/if}
                    {#if item.serial}<span>Serial {item.serial}</span>{/if}
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                {#if item.can.delete}<Button variant="danger" onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
                {#if item.can.transfer}<Button onclick={() => (transferring = item)}>Change custody</Button>{/if}
            </div>
        </header>

        <div class="cols">
            <div>
                <Card title="Details">
                    {#snippet actions()}{#if item.can.edit}<SaveState {details} />{/if}{/snippet}
                    <div class="contents" use:autosave={details.save}>
                        <TextField label="Title" bind:value={form.title} maxlength={160} disabled={!item.can.edit} />
                        <div class="grid grid-cols-2 gap-3">
                            <Select label="Type" bind:value={form.kind} options={evidenceKindOptions} disabled={!item.can.edit} />
                            <TextField label="Serial" bind:value={form.serial} maxlength={64} disabled={!item.can.edit} />
                        </div>
                        <div class="grid grid-cols-2 gap-3">
                            <TextField label="Found at" bind:value={form.location} maxlength={160} disabled={!item.can.edit} />
                            <TextField label="Collected" type="datetime-local" bind:value={form.when} disabled={!item.can.edit} />
                        </div>
                    </div>
                </Card>

                <Card title="Photos" count={item.photos.length}>
                    <Gallery items={item.photos} purpose="evidence.photo" canEdit={item.can.edit}
                        refresh={async () => (await load(true))?.photos}
                        onadd={(url) => run('records.evidence.addPhoto', { url })} onremove={(p) => run('records.evidence.removePhoto', { photo: p.id })} />
                </Card>
            </div>

            <div>
                <Card title="Chain of custody" count={item.custodyTotal ?? item.custody.length}>
                    {#if item.custodyMore}
                        <Button variant="subtle" disabled={loadingOlder} onclick={loadOlder}>{loadingOlder ? 'Loading…' : `Show ${firstStep - 1} earlier steps`}</Button>
                    {/if}
                    <ol class="flex flex-col gap-1.5">
                        {#each item.custody as step, i (step.id)}
                            <li class="row items-start">
                                <span class="w-6 flex-none text-sm font-semibold text-dim">{firstStep + i}</span>
                                <div class="min-w-0 flex-1">
                                    <p class="text-sm font-semibold">{CUSTODY_ACTIONS[step.action] ?? step.action}</p>
                                    {#if step.action === 'transfer'}<p class="text-sm">From {describe(step.fromType, step.fromName)} to {describe(step.toType, step.toName)}</p>
                                    {:else if step.toName}<p class="text-sm">To {describe(step.toType, step.toName)}</p>{/if}
                                    {#if step.reason}<p class="text-sm text-muted">{step.reason}</p>{/if}
                                    <p class="sub"><span>{dateTime(step.at)}</span><span>By {step.byName ?? step.byCid}</span></p>
                                </div>
                            </li>
                        {/each}
                    </ol>
                    <p class="text-[13px] text-dim">Steps are only added, never edited or removed.</p>
                </Card>

                <Card title="Notes" class="fill">
                    {#snippet actions()}
                        <button class="label px-1 hover:text-text" onclick={() => (notesHistory = true)}>Text history</button>
                    {/snippet}
                    <LazyPage load={loadEditor} owner={tab.key} doc="evidence.notes" id={item.id} minHeight={180} class="flex-1" placeholder="Condition, packaging, lab requests. # links reports and cases." />
                </Card>
            </div>

            <div>
                <Card title="Reports" count={item.reports.length}>
                    <Linked type="report" items={item.reports} statuses={REPORT_STATUS} canAdd={item.can.edit && can('reports.view')} canRemove={item.can.edit}
                        onadd={(v) => link('report', v)} onremove={(r) => link('report', r, false)} empty="Not linked to a report." />
                </Card>

                <Card title="Cases" count={item.cases.length}>
                    <Linked type="case" items={item.cases} statuses={CASE_STATUS} canAdd={item.can.edit && can('cases.view')} canRemove={item.can.edit}
                        onadd={(v) => link('case', v)} onremove={(c) => link('case', c, false)} empty="Not linked to a case." />
                </Card>

                <RecordTools type="evidence" id={item.id} bind:tags={item.tags} canEdit={item.can.tags} />
                <Backlinks type="evidence" id={item.id} />
            </div>
        </div>
    {/if}
</div>

{#if transferring && transferring.id === params.id}<Transfer item={transferring} onclose={() => (transferring = null)} ondone={load} onrefresh={refreshCustody} />{/if}
{#if notesHistory && item}<Revisions type="evidence.notes" id={item.id} onclose={() => (notesHistory = false)} />{/if}
