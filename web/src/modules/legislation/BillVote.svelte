<script>
    // Who votes on a bill and how, and once the vote is open the count and the vote buttons.
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { session } from '$lib/session.svelte.js'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Chips from '$lib/components/Chips.svelte'
    import RecordPicker from '$lib/components/RecordPicker.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'

    import { BILL_STATUS, say, voterRoles } from './util.js'

    let { bill, form = $bindable(), preview = $bindable(), previewVersion, editing = false, busy = false, onvote, onstale } = $props()

    const modes = [{ value: 'people', label: 'Named people' }, { value: 'role', label: 'By role' }]
    const choices = {
        yes: { label: 'Yes', tone: 'green' },
        no: { label: 'No', tone: 'red' },
        abstain: { label: 'Abstain', tone: 'grey' },
    }
    const roles = $derived(voterRoles(session.departments.filter(d => d.id === bill.department)))
    const checking = $derived((editing && !bill.toJustice) || bill.can.review)
    let retry = $state(0)
    let error = $state('')
    $effect(() => onPush('policy.changed', event => {
        if (!event?.record || (event.record.type === 'bill' && event.record.id === bill.id)) retry++
    }))
    $effect(() => {
        retry
        previewVersion
        preview = null
        error = ''
        if (!checking) return
        const data = { id: bill.id, revision: bill.revision }
        if (editing) {
            data.quorum = Number(form.quorum)
            data.voters = form.voters.mode === 'role'
                ? { mode: 'role', role: form.voters.role }
                : { mode: 'people', people: [...form.voters.people] }
        }
        let active = true
        const timer = setTimeout(async () => {
            try {
                const result = await call('legislation.previewVoters', data)
                if (active) preview = result
            } catch (err) {
                if (!active) return
                error = say(err)
                if (!busy && ['revision_conflict', 'bad_status'].includes(err.code)) onstale()
            }
        }, 200)
        return () => { active = false; clearTimeout(timer) }
    })
    const voterPeople = $derived((form?.voters.people ?? []).map((id) => ({ type: 'person', id })))
    const audience = $derived.by(() => {
        if (bill.voterCount) return bill.voterCount
        if (form.voters.mode === 'permission') return 'Justice members with voting rights'
        if (form.voters.mode === 'role') return roles.find((r) => r.value === form.voters.role)?.label ?? 'No role selected'
        return form.voters.people.length
    })
    const share = (n) => (bill?.result?.cast || bill?.votes.length ? Math.round((n / Math.max(1, bill.result?.cast ?? bill.votes.length)) * 100) : 0)
</script>

<Card title={editing ? 'Voting rules' : 'Vote'}>
    {#if editing && bill.toJustice}
        <p class="text-sm text-muted">Justice sets the rules and votes on this bill.</p>
    {:else if editing}
        <Chips options={modes} value={form.voters.mode} all={null} onchange={(v) => (form.voters.mode = v)} />
        {#if form.voters.mode === 'people'}
            <RecordPicker types={['person']} multiple label="Voters" value={voterPeople} onchange={(list) => (form.voters.people = [...new Set(list.map((p) => p.id))])} />
        {:else}
            <Select label="Voter role" bind:value={form.voters.role} placeholder="Pick a role" options={roles} />
        {/if}
        <div class="grid grid-cols-3! gap-2">
            <TextField label="Quorum %" type="number" bind:value={form.quorum} />
            <TextField label="Majority %" type="number" bind:value={form.majority} />
            <TextField label="Hours" type="number" bind:value={form.voteHours} />
        </div>
        <p class="text-[13px] text-muted">The voter list closes when voting starts. At least {form.quorum}% must vote. More than {form.majority}% of yes and no votes must be yes.</p>
    {:else}
        <dl class="values tabular-nums">
            <div><dt>Voters</dt><dd>{audience}</dd></div>
            <div><dt>Duration</dt><dd>{bill.voteHours} {bill.voteHours === 1 ? 'hour' : 'hours'}</dd></div>
            <div><dt>Quorum</dt><dd>{bill.quorum}%</dd></div>
            <div><dt>Majority</dt><dd>Over {bill.majority}%</dd></div>
        </dl>
    {/if}

    {#if checking}
        <div class="flex flex-col gap-1 border-t border-line pt-3 text-[13px] text-muted" role="status">
            {#if error}
                <p class="text-danger">{error}</p>
            {:else if preview}
                {#if preview.eligible >= preview.needed}
                    <p class="font-semibold text-text">{preview.eligible} eligible, including offline members. Quorum requires {preview.needed}.</p>
                {:else if preview.invalidRole}
                    <p class="text-danger">Choose a role in the department that owns this bill.</p>
                {:else}
                    <p class="text-danger">Nobody selected can vote. {editing ? 'Choose other voters or check permissions.' : 'Check permissions or return the bill to draft.'}</p>
                {/if}
                {#if preview.outside}<p>Outside this department or unavailable ({preview.outside})</p>{/if}
                {#if preview.noView}<p>Cannot read this bill ({preview.noView})</p>{/if}
                {#if preview.noVote}<p>No permission to vote on this bill ({preview.noVote})</p>{/if}
                {#if preview.overLimit}<p>Beyond the 200-voter limit ({preview.overLimit})</p>{/if}
            {:else}
                <p>Checking voter eligibility…</p>
            {/if}
            {#if error || preview}
                <Button size="sm" variant="subtle" class="self-start" disabled={busy} onclick={() => retry++}>Check again</Button>
            {/if}
        </div>
    {/if}

    {#if bill.status === 'vote' || bill.result}
        <div class="mt-1 flex flex-col gap-2 border-t border-line pt-3">
            {#each Object.entries(choices) as [choice, status] (choice)}
                <div class="flex items-center gap-3 text-sm">
                    <span class="w-16">{status.label}</span>
                    <div class="h-1.5 flex-1 overflow-hidden rounded-full bg-card-hover">
                        <div class="h-full rounded-full" style="width: {share(bill.tally[choice])}%; background: var(--tone-{status.tone})"></div>
                    </div>
                    <span class="w-6 text-right font-semibold tabular-nums">{bill.tally[choice]}</span>
                </div>
            {/each}
        </div>
        {#if bill.result}
            <div class="flex flex-wrap items-center gap-2 text-sm">
                <Badge status={bill.result.passed ? BILL_STATUS.passed : BILL_STATUS.rejected} />
                {#if !bill.result.quorate}<span>No quorum. {bill.result.cast} voted, {bill.result.needed} needed.</span>{/if}
            </div>
        {:else}
            <p class="text-sm text-muted">{bill.votes.length} of {bill.voterCount} voted. {bill.myVote ? `You voted ${bill.myVote}.` : bill.can.vote ? 'You may vote.' : bill.eligible ? 'You cannot currently vote.' : 'You are not a voter on this bill.'}</p>
        {/if}
        {#if bill.can.vote}
            <div class="flex flex-wrap gap-2">
                <Button size="sm" variant="subtle" disabled={busy} onclick={() => onvote('abstain')}>Abstain</Button>
                <Button size="sm" variant="subtle" disabled={busy} onclick={() => onvote('no')}>Vote no</Button>
                <Button size="sm" disabled={busy} onclick={() => onvote('yes')}>Vote yes</Button>
            </div>
        {/if}
        {#each bill.votes as v (v.citizenid)}
            <div class="row">
                <span class="min-w-0 flex-1 text-sm font-semibold wrap-anywhere">{v.name ?? v.citizenid}</span>
                <Badge status={choices[v.choice]} />
            </div>
        {/each}
    {/if}
</Card>
