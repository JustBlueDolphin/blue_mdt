<script>
    import { onMount, untrack } from 'svelte'
    import { Button } from '$kit'
    import { toast } from '$lib/ui.svelte.js'
    import { save } from '../management/api.js'
    import Field from '$lib/components/Field.svelte'
    import GuideTitle from '$lib/components/GuideTitle.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Modal from '$lib/components/Modal.svelte'
    import { trainingCall, trainingDepartment } from './scope.js'
    import { problem } from './common.js'

    let { department, onclose, onsaved, clearLevels = null } = $props()
    const id = untrack(() => department)
    const amount = n => Number.isInteger(n) ? '$' + n.toLocaleString('en-US') : 'Not set'
    let data = $state.raw(null)
    let current = $state.raw(null)
    let name = $state('')
    let payment = $state()
    let reason = $state('')
    let resetting = $state(false)
    let review = $state(false)
    let busy = $state(false)
    let error = $state('')
    const listed = $derived(clearLevels ? data?.grades.filter(g => g.original && clearLevels.includes(g.level)) : data?.grades)
    const after = $derived(resetting ? current.conflict ? current : current.original : { name: name.trim(), payment })
    const duplicate = $derived(!resetting && data?.grades.some(g => g.level !== current?.level &&
        g.name?.toLowerCase() === name.trim().toLowerCase()))
    const invalid = $derived(!resetting && (!Number.isInteger(payment) || payment < 0 || payment > data?.maximum))
    const ready = $derived(!busy && !error && current && !duplicate && !invalid && [...reason.trim()].length >= 3 &&
        (resetting || (name.trim().length > 0 && (name.trim() !== current.name || payment !== current.payment))))
    const messages = {
        above_rank: 'This grade is protected. Reload to check the current job and your access.',
        stale: 'The grade changed while you were editing it. Reload and review the current values.',
        no_permission: 'Go on duty with this police job. You need Qbox boss authority and payroll permission.',
        pay_failed: 'The change could not be verified. Reload the current grade before trying again.',
        name_taken: 'Another grade now uses this title. Reload to see the current ranks.',
        session_changed: 'Your session changed. Check the current grade before trying again.',
    }
    const explain = err => messages[err?.code ?? err] ?? problem(err)

    function select(grade = null, reset = false) {
        if (busy || grade?.lock) return
        name = grade?.name ?? ''
        payment = grade?.payment
        current = grade
        resetting = !!grade && (reset || grade.conflict || grade.resetOnly || !!clearLevels)
        review = false
        reason = error = ''
    }
    async function load() {
        select()
        busy = true
        data = null
        try { data = await trainingCall('grades', { department: id }) }
        catch (err) { error = explain(err) }
        finally { busy = false }
    }
    onMount(() => { load() })
    function close() { if (!busy) onclose() }
    async function commit() {
        if (!review || !ready) return
        busy = true
        const { version, name: title, payment: pay, bank, boss, conflict, level } = current
        const result = await save('pd.pay', {
            department: id, job: data.job, level, reason: reason.trim(), confirm: true, reset: resetting,
            expected: { version, name: title, payment: pay, bank, boss, conflict },
            ...(resetting ? {} : after),
        }, null, err => { error = explain(err) })
        busy = false
        if (result) {
            toast('Grade ' + result.level + ' saved · ' + result.name + ' · ' + amount(result.payment), 'success')
            onsaved()
            await load()
        }
    }
</script>

<Modal title={clearLevels ? 'Review pay overrides' : 'Ranks and pay'} width={650} draftKey={false} onclose={close}>
    {#if data}
        <div class="heading">
            <strong>{data.label}</strong>
            <span>{data.job} · {clearLevels ? listed.length + (listed.length === 1 ? ' affected override' : ' affected overrides') : data.grades.length + ' job grades'}</span>
        </div>
    {/if}
    {#if error}
        <p class="text-danger text-sm" role="alert">{error}</p>
    {:else if !data}
        <p role="status" class="text-sm text-muted">Loading job grades…</p>
    {:else if clearLevels && !listed.length}
        <p class="text-sm" role="status">No listed overrides remain. Close this window to review and save the department change.</p>
    {:else if !current}
        <div class="grades">
            <div class="grade columns"><span>Job rank</span><span>Per paycheck</span></div>
            {#each listed as grade (grade.level)}
                <button class="grade" disabled={!!grade.lock} aria-label={(grade.lock ? 'Protected' : grade.resetOnly || clearLevels ? 'Clear override for' : 'Edit') + ' grade ' + grade.level + ' · ' + grade.name}
                    onclick={() => select(grade)}>
                    <div>
                        <strong>{grade.name}</strong>
                        <p class="sub">Grade {grade.level} · {grade.lock || (grade.resetOnly ? 'Clear override only' : grade.conflict ? 'Changed outside MDT' : grade.original ? 'MDT override' : 'Qbox default')}</p>
                    </div>
                    <span class="wage">{amount(grade.payment)}</span>
                    <Icon name={grade.lock ? 'lock' : 'right'} size={15} />
                </button>
            {/each}
        </div>
        <p class="text-sm text-muted">Pay applies to everyone at that job grade. Qbox controls the payment schedule. To change MDT access, use Roles or Permissions.</p>
    {:else}
        <h3 class="font-semibold wrap-anywhere">Grade {current.level} · {current.name}</h3>
        {#if current.resetOnly}
            <p class="warning">This grade is below the department minimum. You can only clear its saved override.</p>
        {/if}
        {#if current.conflict}
            <p class="warning">This job changed outside the MDT. Clearing the saved override keeps the current Qbox rank and pay.</p>
        {/if}
        {#if review}
            <div class="comparison">
                <div><span>Current</span><strong>{current.name}</strong><b>{amount(current.payment)}</b></div>
                <Icon name="right" size={16} />
                <div><span>{resetting ? 'Qbox' : 'Proposed'}</span><strong>{after.name}</strong><b>{amount(after.payment)}</b></div>
            </div>
            <p class="text-sm wrap-anywhere whitespace-pre-wrap">{reason.trim()}</p>
            <p class="text-sm text-muted">This applies to every grade {current.level} officer in {data.label}. Job membership, boss rights, bank access and certifications stay the same.</p>
            {#if after.payment === 0}<p class="warning">No paycheck will be issued for this grade.</p>{/if}
        {:else}
            {#if resetting}
                <p class="text-sm">Use <strong>{after.name}</strong> at <strong>{amount(after.payment)}</strong> per paycheck.</p>
                {#if !current.conflict && !current.resetOnly && !clearLevels}<button class="link" onclick={() => resetting = false}>Edit values instead</button>{/if}
            {:else}
                <div class="inputs">
                    <Field label="Rank title">
                        <input aria-label="Rank title" class="field" maxlength="64" bind:value={name} />
                    </Field>
                    <Field label="Pay per paycheck ($)">
                        <input aria-label="Pay per paycheck ($)" class="field" type="number" min="0" max={data.maximum} step="1" bind:value={payment} />
                    </Field>
                </div>
                <GuideTitle department={trainingDepartment()} taken={data.grades.filter(g => g.level !== current.level).map(g => g.name)}
                    onchoose={title => name = title} />
                {#if duplicate}<p role="alert" class="text-sm text-danger">Another grade already uses this title.</p>{/if}
                {#if invalid}<p role="alert" class="text-sm text-danger">Enter a whole amount from $0 to {amount(data.maximum)}.</p>{/if}
                {#if current.original}
                    <button class="link" onclick={() => resetting = true}>Restore Qbox default · {current.original.name} · {amount(current.original.payment)}</button>
                {/if}
            {/if}
            <Field label="Reason for change">
                <textarea class="field" aria-label="Reason for change" rows="3" maxlength="500" placeholder="Add a reason for the department audit log" bind:value={reason}></textarea>
            </Field>
        {/if}
    {/if}
    {#snippet footer()}
        {#if error}
            <Button variant="subtle" onclick={close}>Cancel</Button>
            <Button onclick={load}>Reload grades</Button>
        {:else if current}
            <Button variant="subtle" disabled={busy} onclick={() => review ? review = false : select()}>{review ? 'Back' : 'Cancel'}</Button>
            {#if review}
                <Button disabled={!ready} onclick={commit}>{busy ? 'Saving…' : resetting ? 'Clear override' : 'Save grade'}</Button>
            {:else}
                <Button disabled={!ready} onclick={() => review = true}>Review change</Button>
            {/if}
        {:else}
            <Button variant="subtle" disabled={busy} onclick={close}>Done</Button>
        {/if}
    {/snippet}
</Modal>

<style>
    .heading { display: flex; align-items: baseline; justify-content: space-between; gap: 5px 12px; flex-wrap: wrap; overflow-wrap: anywhere; }
    .heading span, .comparison span, .columns { font-size: 13px; color: var(--text-muted); }
    .grade { display: grid; width: 100%; grid-template-columns: minmax(0, 1fr) auto 18px; gap: 12px; align-items: center; text-align: left; padding: 10px 12px; }
    .grades { background: var(--well); border-radius: var(--radius); }
    .grade > div { overflow-wrap: anywhere; font-size: 15px; }
    .grade:not(.columns) { border-top: 1px solid var(--line); }
    .grade:enabled:hover { background: var(--card-hover); }
    .grade:disabled { cursor: default; opacity: 1; color: var(--text-muted); }
    .wage, .comparison b { font-weight: 600; font-variant-numeric: tabular-nums; }
    .inputs, .comparison { display: grid; grid-template-columns: minmax(0,1fr) minmax(0,40%); gap: 12px; }
    .comparison { grid-template-columns: minmax(0,1fr) auto minmax(0,1fr); background: var(--well); border-radius: var(--radius); align-items: center; padding: 14px; }
    .comparison > div { display: grid; gap: 5px; overflow-wrap: anywhere; }
    .warning { color: var(--tone-amber); font-size: 14px; }
    .field { width: 100%; min-width: 0; padding: 9px 12px; font-size: 14px; }
    .link { text-align: left; font-size: 14px; color: var(--tone-blue); text-decoration: underline; text-underline-offset: 3px; }
    :global(.narrow) .inputs { grid-template-columns: minmax(0,1fr); }
</style>
