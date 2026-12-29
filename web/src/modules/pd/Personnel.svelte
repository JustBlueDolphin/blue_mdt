<script>
    import { Button } from '$kit'
    import { trainingCall, trainingDepartment } from './scope.js'
    const police = $derived(trainingDepartment()?.type === 'police')
    import { date, dateTime } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import { session } from '$lib/session.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import StatusPill from '$lib/components/StatusPill.svelte'
    import { eventNames, issueOptions, outcomes, problem, status, withinUnit } from './common.js'

    let { data, department, citizenid, visible, revision, refresh, edit, loading, certificate } = $props()
    let page = $state(1)
    let reading = $state(true)
    const updating = $derived(loading || reading)
    let file = $state(null)
    let roles = $state()
    let error = $state(null)
    const member = $derived(file?.member)
    const byName = (a, b) => a.name.localeCompare(b.name)
    const assigned = $derived(file?.roles.filter(role => role.grade || role.manual).sort(byName) ?? [])
    const canDelegate = role => session.me?.superadmin || role.rank < data.can.rank
    const available = $derived(file?.roles.filter(role => !role.defaultRole && !role.grade && !role.manual && canDelegate(role)).sort(byName) ?? [])
    const issuable = $derived(file ? issueOptions(data.catalog, file) : [])
    const outcome = key => outcomes.find(o => o.value === key)?.label
    const order = { expired: 0, due: 1, active: 2, revoked: 3 }
    const priority = c => c.certificate === certificate ? -1 : order[c.status]
    const awards = $derived(file ? [...file.certificates].sort((a, b) => priority(a) - priority(b)) : [])

    $effect(() => {
        reading = true
        if (!visible) return
        revision
        session.generation
        let current = true
        trainingCall('file', { department, citizenid, page, perPage: 8 }).then(next => {
            if (!current) return
            file = next
            error = null
        }).catch(err => {
            if (!current) return
            file = null
            error = problem(err)
        }).finally(() => { if (current) reading = false })
        return () => { current = false }
    })

    function show(kind, item) {
        // Snapshot the displayed version and person. A directory push must never redirect an open form.
        if (updating) return
        edit(kind, { file, catalog: data.catalog, available, entry: item, resetPage: () => page = 1,
            reviewRoles: file.can.assign && assigned.some(role => role.manual && canDelegate(role))
                ? () => roles?.scrollIntoView({ block: 'center' }) : null })
    }
</script>

<div class="personnel" aria-label="Personnel file" aria-busy={updating} role="region">
    {#if error}
        <div class="flex items-center gap-3 text-sm">
            <p role="alert" class="text-danger">{error}</p><Button onclick={refresh}>Try again</Button>
        </div>
    {:else if !file}
        <p role="status" class="p-4 text-sm text-dim">Loading file…</p>
    {:else}
        <header class="identity card">
            <Avatar name={member.name} src={member.photo} size={52} />
            <div class="min-w-0 flex-1 basis-52">
                <h2 class="wrap-anywhere text-xl font-bold">{member.name}</h2>
                <div class="facts">
                    {#if member.jobTitle}<span>{member.jobTitle}</span>{/if}
                    {#if assigned.length === 1}<span>Access role · {assigned[0].name}</span>
                    {:else if assigned.length > 1}<span>{assigned.length} MDT roles</span>{/if}
                    {#if member.callsign}<span>{member.callsign}</span>{/if}
                    <span>{member.citizenid}</span>
                    <StatusPill value={member.status} />
                </div>
            </div>
            <div class="flex flex-wrap gap-2">
                <Button variant="subtle" onclick={() => open('officer', { citizenid })}>{police ? 'Officer profile' : 'Staff profile'}</Button>
                {#if police && file.can.employment}
                    <Button variant="subtle" disabled={updating} onclick={() => show('employment')}>Employment</Button>
                {/if}
                {#if file.can.train}
                    <Button variant="subtle" disabled={updating} onclick={() => show('training')}><Icon name="book" size={15} />Log training</Button>
                {/if}
                {#if file.can.certify && issuable.length}
                    <Button disabled={updating} onclick={() => show('issue')}><Icon name="badge" size={16} />Issue certification</Button>
                {/if}
            </div>
        </header>

        {#if file.followups.length}
            <Card title="Training follow-ups" count={file.followups.length}>
                {#each file.followups as item (item.id)}
                    <div class="row">
                        <span class="attention"><Icon name="clock" size={16} /></span>
                        <div class="min-w-0 flex-1">
                            <div class="wrap-anywhere text-sm font-semibold">{item.title}</div>
                            <p class="wrap-anywhere mt-1 whitespace-pre-wrap text-sm text-muted">{item.note}</p>
                            <div class="sub">{item.by} · {dateTime(item.at)}</div>
                        </div>
                        {#if file.can.train}<Button size="sm" disabled={updating} onclick={() => show('complete', item)}>Complete</Button>{/if}
                    </div>
                {/each}
            </Card>
        {/if}

        <div class="columns">
            <Card title="Certifications" count={awards.length}>
                {#each awards as award (award.certificate)}
                    {@const definition = data.catalog.find(c => c.id === award.certificate)}
                    <div class="row flex-wrap">
                        <div class="min-w-0 flex-1 basis-48">
                            <div class="flex flex-wrap items-center gap-2">
                                <strong class="wrap-anywhere text-sm">{award.name}</strong>
                                {#if award.specialtyTitle}
                                    <span class="wrap-anywhere text-sm font-semibold" class:unit-rank={award.status === 'active' || award.status === 'due'}>
                                        {award.specialtyTitle}
                                    </span>
                                {/if}
                                <Badge status={status[award.status]} />
                            </div>
                            <div class="sub">
                                {#if award.status === 'revoked'}<span>Revoked {date(award.at)}</span>
                                {:else if award.expiresAt}<span>{award.status === 'expired' ? 'Expired' : 'Expires'} {date(award.expiresAt)}</span>
                                {:else}<span>No expiry</span>{/if}
                                <span>{award.by}</span>
                                {#if definition?.archived}<span>Archived</span>{/if}
                            </div>
                        </div>
                        {#if file.can.certify && award.status !== 'revoked' && withinUnit(definition, award)}
                            <div class="flex flex-wrap gap-1">
                                {#if award.specialtyRank && !definition.archived && definition.rankLimit > 1 && award.status !== 'expired'}
                                    <Button size="sm" variant="subtle" disabled={updating} onclick={() => show('rank', award)}>Change rank</Button>
                                {/if}
                                {#if definition && !definition.archived && ['expired', 'due'].includes(award.status)}
                                    <Button size="sm" disabled={updating} onclick={() => show('renew', award)}>Renew</Button>
                                {/if}
                                <Button variant="subtle" size="sm" disabled={updating} onclick={() => show('revoke', award)}>Revoke</Button>
                            </div>
                        {/if}
                    </div>
                {:else}
                    <p class="text-sm text-muted">No certifications recorded.</p>
                    {#if !data.catalog.length && data.can.manage}
                        <div><Button variant="subtle" size="sm" onclick={() => edit('catalog')}>New certification</Button></div>
                    {/if}
                {/each}
            </Card>

            <div bind:this={roles} class="min-w-0">
                <Card title="MDT roles" count={assigned.length}>
                    {#snippet actions()}
                        {#if file.can.assign && available.length}
                            <Button size="sm" variant="subtle" disabled={updating} onclick={() => show('grant')}><Icon name="plus" size={14} />Assign role</Button>
                        {/if}
                    {/snippet}
                    {#each assigned as role (role.id)}
                        <div class="row flex-wrap">
                            <div class="min-w-0 flex-1">
                                <strong class="wrap-anywhere text-sm">{role.name}</strong>
                                <div class="sub">
                                    {#if role.grade}<span>{role.defaultRole ? 'Department default' : 'Automatic'}</span>{/if}
                                    {#if role.manual}
                                        <span class="wrap-anywhere">{role.jobs?.length ? 'Assigned for ' + role.jobs.join(', ') : 'Assigned without a job restriction'}</span>
                                    {/if}
                                    {#if file.can.assign}<span>Delegation priority {role.rank}</span>{/if}
                                </div>
                            </div>
                            {#if file.can.assign && role.manual && canDelegate(role)}
                                <Button variant="subtle" size="sm" disabled={updating} onclick={() => show('remove', role)}>Remove role</Button>
                            {/if}
                        </div>
                    {:else}
                        <p class="text-sm text-muted">No roles assigned.</p>
                    {/each}
                </Card>
            </div>
        </div>

        {#if file.can.history}
            <Card title="Training and certification history" count={file.history.total}>
                {#each file.history.rows as event (event.id)}
                    <div class="row items-start">
                        <div class="history-icon">
                            <Icon name={event.kind === 'training' ? 'book' : event.kind === 'complete' ? 'check' : 'badge'} size={18} />
                        </div>
                        <div class="min-w-0 flex-1 text-sm">
                            <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
                                <strong class="wrap-anywhere">{event.title}</strong>
                                <span class="text-muted">{eventNames[event.kind]}</span>
                                {#if event.specialtyTitle}
                                    <span class="wrap-anywhere">{event.previousTitle ? event.previousTitle + ' → ' : ''}{event.specialtyTitle}</span>
                                {/if}
                                {#if event.result}
                                    <Badge status={{ label: outcome(event.result), tone: event.result === 'followup' ? 'amber' : event.result === 'passed' ? 'green' : 'blue' }} />
                                {/if}
                            </div>
                            {#if event.note}<p class="wrap-anywhere mt-1 whitespace-pre-wrap text-muted">{event.note}</p>{/if}
                            <div class="sub"><span>{event.by}</span><span>{dateTime(event.at)}</span>
                                {#if event.expiresAt}<span>Expiry {date(event.expiresAt)}</span>{/if}
                            </div>
                        </div>
                    </div>
                {:else}
                    <p class="text-sm text-muted">No training or certification entries yet.</p>
                {/each}
                {#if file.history.total > file.history.perPage}
                    <Pagination {page} total={file.history.total} perPage={file.history.perPage} onchange={next => page = next} />
                {/if}
            </Card>
        {/if}
    {/if}
</div>

<style>
    .personnel { display: flex; flex-direction: column; gap: 12px; min-width: 0; min-height: 0; overflow-y: auto; container-type: inline-size; }
    .identity { display: flex; flex-direction: row; flex-wrap: wrap; align-items: center; gap: 14px; padding: 16px; }
    .columns { display: grid; grid-template-columns: minmax(0, 1.6fr) minmax(290px, 1fr); align-items: start; gap: 12px; }
    .history-icon { color: var(--tone-blue); padding-top: 2px; }
    .attention { color: var(--tone-amber); }
    .unit-rank { color: var(--tone-blue); }
    @container (max-width: 735px) { .columns { display: flex; flex-direction: column; align-items: stretch; } }
    :global(.narrow) .personnel { overflow: visible; }
</style>
