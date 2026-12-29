<script>
    // One hearing: when and where, the judge, the parties and who attended.
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { dateTime, limit } from '$lib/format.js'
    import { close, open, setTitle } from '$lib/router.svelte.js'
    import { confirm, toast } from '$lib/ui.svelte.js'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import RecordTools from '$lib/components/RecordTools.svelte'
    import RefChip from '$lib/components/RefChip.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Visibility from '$lib/components/Visibility.svelte'
    import { changed, merged } from '$lib/autosave.js'
    import SentenceAction from './SentenceAction.svelte'
    import Parties from './Parties.svelte'
    import { ATTENDANCE, HEARING_KINDS, HEARING_STATUS, fail, fromLocalInput, hearingKind, hearingTimeError, toLocalInput } from './util.js'

    let { params = {}, tab } = $props()

    let hearing = $state(null)
    let error = $state(null)
    let form = $state(null)
    let saved = $state(null)
    let request = 0
    let busy = $state(false)

    const formOf = (h) => ({
        title: h.title, kind: h.kind, status: h.status, when: toLocalInput(h.startsAt), duration: h.duration, courtroom: h.courtroom ?? '', caseNo: h.caseNo ?? '',
        judge: h.judge ? { type: 'person', id: h.judge, title: h.judgeName } : null,
        parties: h.parties.filter((p) => p.role !== 'judge').map((p) => ({ citizenid: p.citizenid, role: p.role, name: p.name })),
    })

    async function load(refresh = false) {
        const current = ++request
        try {
            const next = await call('courts.hearing', { id: params.id })
            if (current !== request) return
            // A clerk can be typing a reschedule when a judge marks attendance on the same hearing.
            const values = formOf(next)
            const keep = refresh === true && hearing?.id === next.id && editing && next.can.edit
            form = keep ? merged(form, saved, values) : values
            saved = $state.snapshot(values)
            hearing = next
            error = null
            setTitle(tab.key, hearing.title, hearing.id + ' • ' + hearingKind(hearing.kind))
        } catch (err) {
            if (current === request) error = errorText(err)
        }
    }

    $effect(() => {
        params.id
        load()
    })
    $effect(() => onPush('hearings.changed', (data) => data?.id === params.id && !busy && load(true)))

    const dirty = $derived(form !== null && !!changed(form, saved))
    const editing = $derived(hearing?.can.edit === true)
    const statuses = Object.entries(HEARING_STATUS).map(([value, s]) => ({ value, label: s.label }))

    const tooMany = $derived(form?.judge && form.parties.length >= 20)
    const timeError = $derived(form && form.when !== saved?.when ? hearingTimeError(form.when) : null)
    const durationError = $derived(form ? limit(Number(form.duration), 5, 720) : null)
    const invalid = $derived(!form?.title.trim() || !!timeError || !!durationError || tooMany)
    function party(p) {
        return hearing.parties.find((row) => row.citizenid === p.citizenid && row.role === p.role)
    }
    async function save(status = null) {
        if (busy || invalid) return
        const edits = status ? { status } : changed($state.snapshot(form), saved)
        if (!edits) return
        if ('when' in edits) { edits.startsAt = fromLocalInput(edits.when); delete edits.when }
        if ('duration' in edits) edits.duration = Number(edits.duration)
        if ('judge' in edits) edits.judge = edits.judge?.id ?? ''
        if (edits.parties) edits.parties = edits.parties.map(({ citizenid, role }) => ({ citizenid, role }))
        busy = true
        try {
            const { aclSkipped } = await call('courts.updateHearing', { id: hearing.id, ...edits })
            toast(aclSkipped ? 'Saved. You may not add named readers, so new parties do not get access.' : 'Saved', aclSkipped ? 'info' : 'success')
            await load()
        } catch (err) {
            fail(err)
        } finally {
            busy = false
        }
    }

    async function mark(p, select) {
        if (busy || !p) return
        const value = select.value
        busy = true
        try {
            await call('courts.attendance', { id: hearing.id, citizenid: p.citizenid, role: p.role, value })
            p.attendance = value === 'none' ? null : value
        } catch (err) {
            select.value = p.attendance ?? 'none'
            fail(err)
            await load(true)
        } finally { busy = false }
    }

    async function remove() {
        if (!(await confirm({ title: 'Delete this hearing?', body: 'It leaves the calendar and the docket. Parties are not notified.', confirm: 'Delete', danger: true }))) return
        try {
            await call('courts.deleteHearing', { id: hearing.id })
            close(tab.key)
        } catch (err) {
            fail(err)
        }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger">{error} <button class="underline" onclick={load}>Try again</button></p>
    {:else if !hearing || !form}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <div class="min-w-0 flex-1">
                <h1 class="truncate" title={hearing.title}>{hearing.title}</h1>
                <div class="facts">
                    <Badge status={HEARING_STATUS[hearing.status]} /><Visibility value={hearing.visibility} />
                    <span>{hearingKind(hearing.kind)}</span><span>{hearing.id}</span>
                    <span>{dateTime(hearing.startsAt)}</span><span>{hearing.duration} min</span>
                    {#if hearing.courtroom}<span>{hearing.courtroom}</span>{/if}
                </div>
            </div>
            {#if hearing.can.delete}<Button variant="danger" disabled={busy} onclick={remove}><Icon name="trash" size={16} /> Delete</Button>{/if}
            {#if editing}<Button disabled={busy || !dirty || invalid} onclick={() => save()}>Save changes</Button>{/if}
        </header>
        {#if hearing.overdue}
            <div class="notice flex flex-wrap items-center gap-2" style="--tone: var(--tone-amber)">
                <span class="flex-1">The scheduled time has passed.</span>
                {#if editing}
                    {#each ['held', 'adjourned', 'missed'] as status}
                        <Button variant="subtle" size="sm" disabled={busy || dirty} onclick={() => save(status)}>{HEARING_STATUS[status].label}</Button>
                    {/each}
                {/if}
            </div>
        {/if}
        <div class="cols">
            <div>
                <Card title="Details">
                    <TextField label="Title" bind:value={form.title} maxlength={160} disabled={!editing || busy} />
                    <div class="grid grid-cols-2 gap-3">
                        <Select label="Type" bind:value={form.kind} options={HEARING_KINDS} disabled={!editing || busy} />
                        <Select label="Status" bind:value={form.status} options={statuses} disabled={!editing || busy} />
                    </div>
                    <TextField label="Case number" bind:value={form.caseNo} maxlength={32} disabled={!editing || busy} />
                    <TextField label="Starts" type="datetime-local" bind:value={form.when} error={timeError} disabled={!editing || busy} />
                    <div class="grid grid-cols-2 gap-3">
                        <TextField label="Minutes" type="number" bind:value={form.duration} error={durationError} disabled={!editing || busy} />
                        <TextField label="Courtroom" bind:value={form.courtroom} maxlength={48} disabled={!editing || busy} />
                    </div>
                    {#if editing}
                        <RecordPicker types={['person']} label="Judge" bind:value={form.judge} disabled={busy} />
                        <p class="text-[13px] text-muted">Save changes to notify parties of a new time, courtroom or cancellation. Attendance saves separately.</p>
                    {/if}
                </Card>
            </div>
            <div>
                <Card title="Parties and attendance" count={form.parties.length + Number(!!form.judge)}>
                    <Parties bind:parties={form.parties} hearing judge={form.judge} editing={editing && !busy}>
                        {#snippet actions(p)}
                            {@const row = party(p)}
                            {#if row}
                                <SentenceAction person={row} hearingId={hearing.id} />
                                {#if editing}
                                    <div data-no-draft>
                                        <select class="h-9 rounded-md bg-well px-2 text-sm" disabled={busy} aria-label="Attendance of {row.name ?? row.citizenid}"
                                            value={row.attendance ?? 'none'} onchange={(e) => mark(row, e.currentTarget)}>
                                            {#each ATTENDANCE as a (a.value)}<option value={a.value}>{a.label}</option>{/each}
                                        </select>
                                    </div>
                                {:else}
                                    <Badge status={{ label: ATTENDANCE.find((a) => a.value === (row.attendance ?? 'none'))?.label, tone: row.attendance === 'missed' ? 'red' : row.attendance === 'attended' ? 'green' : 'grey' }} />
                                {/if}
                            {:else}<span class="text-[13px] text-muted">Save to mark attendance</span>{/if}
                        {/snippet}
                    </Parties>
                    {#if tooMany}<p class="text-sm text-danger">Keep up to 19 parties plus the judge.</p>{/if}
                </Card>
            </div>
            <div>
                {#if hearing.docId}
                    <Card title="Court document">
                        <RefChip type="court_doc" id={hearing.docId} />
                        <Button variant="subtle" onclick={() => open('court-doc', { id: hearing.docId })}>Open court document</Button>
                    </Card>
                {/if}
                <RecordTools type="hearing" id={hearing.id} bind:tags={hearing.tags} canEdit={hearing.can.edit} />
                <Backlinks type="hearing" id={hearing.id} />
            </div>
        </div>
    {/if}
</div>
