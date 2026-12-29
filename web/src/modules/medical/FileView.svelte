<script>
    import { Button } from '$kit'
    import { dateTime } from '$lib/format.js'
    import { setTitle } from '$lib/router.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import BodyMap from './BodyMap.svelte'
    import { hasObservations, money, summary, purposes, outcomes } from './common.js'

    let { file, tab, page, settle = null, decideIcu = null, actions, chartActions = null, navigation = null, orderDetails = null } = $props()
    const showMap = $derived(hasObservations(file))
    const details = $derived([
        ['Allergies', file.profile.allergies], ['Blood type', file.profile.blood],
        ['Conditions', file.profile.conditions], ['Regular medicine', file.profile.medicine],
        ['Height', file.profile.height ? file.profile.height + ' cm' : ''],
        ['Weight', file.profile.weight ? file.profile.weight + ' kg' : ''],
        ['Emergency contact', file.profile.contact],
    ])

    $effect(() => {
        setTitle(tab.key, file.name, file.id + ' - Patient file')
        return () => setTitle(tab.key, 'Medical')
    })
</script>

<header class="card head">
    <Avatar name={file.name} size={52} />
    <div class="min-w-48 flex-1">
        <h1 class="truncate" title={file.name}>{file.name}</h1>
        <div class="facts">
            {#if !file.can}<Badge status={{ label: 'Read only', tone: 'grey' }} /><span>Case #{file.caseNumber}</span>{/if}
            {#if file.can && file.icu?.active}<Badge status={{ label: 'In ICU', tone: 'amber' }} />{/if}
            <span>{file.id}</span>
            <span>{file.dob ? 'Born ' + file.dob : 'Date of birth unknown'}</span>
            {#if file.can}<span>{file.scene?.near ? 'Within 5 m' : 'Manual entry'}</span>{/if}
        </div>
    </div>
    <div class="flex flex-wrap gap-2">{@render actions()}</div>
    {@render navigation?.()}
</header>

{#if file.warning}
    <div class="notice flex flex-wrap items-center gap-x-4 gap-y-1" style="--tone: var(--tone-amber)">
        <p class="min-w-48 flex-1 break-words"><strong class="mr-2 text-[var(--tone)]">Medical alert</strong>{file.warning}</p>
        {#if file.can}<span class="text-[13px]">{file.released ? 'Shared with police and DOJ' : 'Medical only'}</span>{/if}
    </div>
{/if}

<div class="cols">
    <div>
        {#if file.can && file.icu}
            <Card title="Intensive care">
                {#snippet actions()}
                    {#if decideIcu && (file.can.icuStepdown || file.can.icuAdmit)}
                        <Button size="sm" variant="subtle" onclick={decideIcu}>{file.icu.active ? 'Step down from ICU' : 'Admit to ICU'}</Button>
                    {/if}
                {/snippet}
                {#if file.icu.version}
                    <div class="flex flex-col gap-2 break-words text-sm">
                        <div>
                            <span class="font-semibold">{file.icu.active ? 'Admitted to ICU' : 'Stepped down from ICU'}</span>
                            <p class="sub"><span>{dateTime(file.icu.at)}</span><span>{file.icu.clinician}</span></p>
                        </div>
                        <p class="whitespace-pre-wrap">{file.icu.reason}</p>
                    </div>
                {:else}
                    <p class="text-sm text-muted">No ICU admissions recorded.</p>
                {/if}
            </Card>
        {/if}
        <Card title="Patient chart" actions={chartActions}>
            <dl class="values">
                {#each details as [label, value] (label)}
                    <div><dt>{label}</dt><dd class="whitespace-pre-wrap">{value || 'Not recorded'}</dd></div>
                {/each}
            </dl>
        </Card>
        {@render orderDetails?.()}
    </div>

    <div class:wide={!showMap}>
        <Card title="Care and certificates" count={file.history.total}>
            {#each file.history.rows as entry (entry.id)}
                {@const d = entry.details}
                <article class="part flex flex-col gap-1 break-words text-sm">
                    <div>
                        <div class="flex flex-wrap items-center justify-between gap-2">
                            <h3 class="min-w-0 text-[15px] font-semibold">
                                {#if entry.kind === 'treatment'}{outcomes[d.outcome]}, {d.location}
                                {:else if entry.kind === 'stay'}{d.label}, bed {d.index}
                                {:else if entry.kind === 'icu'}{d.active ? 'Admitted to ICU' : 'Stepped down from ICU'}
                                {:else}{purposes[d.purpose]} certificate{/if}
                            </h3>
                            {#if entry.kind === 'certificate' && d.purpose !== 'death'}
                                <Badge status={d.result === 'fit' ? { label: 'Fit', tone: 'green' } : { label: 'Not fit', tone: 'red' }} />
                            {/if}
                        </div>
                        <p class="sub">
                            <span>{dateTime(entry.at)}</span>
                            {#if entry.kind !== 'stay'}<span>{entry.clinician}</span>{/if}
                            <span>{entry.service === 'ambulance' ? 'EMS' : entry.service === 'hospital' ? 'Hospital' : entry.service}</span>
                            {#if d.minutes}<span>{d.minutes} min</span>{/if}
                        </p>
                    </div>
                    {#if entry.kind === 'treatment'}
                        {#if d.call}
                            <p class="sub"><span>Call #{d.call.id}</span><span>{d.call.code} {d.call.title}</span>{#if d.call.at}<span>{dateTime(d.call.at)}</span>{/if}</p>
                        {/if}
                        {#if d.findings}<p>{d.findings}</p>{/if}
                        {@const injuries = summary(d)}
                        {#if injuries.length}
                            <p class="sub text-muted">{#each injuries as injury}<span>{injury}</span>{/each}</p>
                        {/if}
                        <p class="whitespace-pre-wrap">{d.treatment}</p>
                        {#if d.medicine}<p><span class="mr-2 text-muted">Medicine given</span>{d.medicine}</p>{/if}
                    {:else if entry.kind === 'icu'}
                        <p class="whitespace-pre-wrap">{d.reason}</p>
                    {:else if entry.kind === 'stay'}
                        <p>Checked in {dateTime(d.since)}</p>
                        <p>Care taken over by {entry.clinician}</p>
                    {:else if d.notes}
                        <p class="whitespace-pre-wrap">{d.notes}</p>
                    {/if}
                    {#if entry.bill > 0}
                        <div class="row py-0">
                            <span class="font-semibold">{money(entry.bill)}</span>
                            <Badge status={entry.settled ? { label: 'Paid', tone: 'green' } : { label: 'Open', tone: 'amber' }} />
                            {#if !entry.settled && file.can?.settle && settle}
                                <span class="flex-1"></span>
                                <Button size="sm" variant="subtle" onclick={() => settle(entry)}>Mark paid</Button>
                            {/if}
                        </div>
                    {/if}
                </article>
            {:else}
                <p class="text-sm text-dim">No care or certificates recorded.</p>
            {/each}
            {#if file.history.total > 10}
                <Pagination page={file.history.page} perPage={10} total={file.history.total} onchange={page} />
            {/if}
        </Card>
    </div>

    {#if showMap}
        <div>
            <Card title="Injuries at last check">
                <BodyMap injuries={file.scene.injuries} readonly />
                <div class="row">
                    <span class="flex-1 text-sm font-semibold">Bleeding</span>
                    <span class="text-sm text-muted">{file.scene.bleed ? file.scene.bleed + ' / 4' : 'None'}</span>
                </div>
            </Card>
        </div>
    {/if}
</div>
