<script>
    // Which departments read which departments' records, per record type. Sharing is always read-only: it never
    // lets another department edit, approve, seal or delete. Rows own the records, columns read them.
    import { Button } from '$kit'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import Select from '$lib/components/Select.svelte'
    import Setting from './Setting.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { explain, mcall, save } from './api.js'

    let { version = 0 } = $props()

    let type = $state('*')
    let data = $state(null)
    let error = $state(null)
    let mutual = $state(false)
    let busy = $state(false)

    async function load() {
        try {
            data = await mcall('management.sharing', { type })
            error = null
        } catch (err) {
            error = explain(err)
        }
    }

    $effect(() => {
        version
        type
        load()
    })

    const may = (id) => data.editable.includes(id)
    const ruleOf = (owner, viewer) => data.matrix[String(owner)]?.[String(viewer)] ?? { allowed: false }
    const NEXT = { default: 'allow', allow: 'block', block: 'default' }
    const effectOf = (rule) => (rule.explicit === true ? 'allow' : rule.explicit === false ? 'block' : 'default')

    async function toggle(owner, viewer) {
        if (busy || !may(owner.id) || (mutual && !may(viewer.id))) return
        busy = true
        const effect = NEXT[effectOf(ruleOf(owner.id, viewer.id))]
        const done = await save('management.sharing.set', { type, owner: owner.id, viewer: viewer.id, effect, mutual }, null)
        busy = false
        if (done) load()
    }

    const choices = $derived(data?.types.map((t) => ({ value: t.name, label: t.label })) ?? [])
    const nextAction = { default: 'Allow access', allow: 'Block access', block: 'Use the default' }
</script>

{#if error}
    <p class="text-sm text-danger" role="alert">{error}</p>
    <div><Button onclick={load}>Try again</Button></div>
{:else if !data}
    <p class="text-sm text-dim">Loading…</p>
{:else}
    <Card title="Record sharing">
        {#snippet actions()}
            <Setting label="Set both ways" checked={mutual} onchange={(v) => (mutual = v)} />
        {/snippet}
        <div class="flex flex-wrap items-end gap-3">
            <Select label="Record type" bind:value={type} options={choices} class="w-64 max-w-full" />
            <p class="min-w-52 flex-1 text-[13px] text-muted">
                Find the owner on the left and the reader at the top. Sharing lets the reader view records without editing them.
                {#if mutual}You can only set both ways for departments you manage.{/if}
            </p>
        </div>

        {#if data.departments.length < 2}
            <p class="text-sm text-dim">You need at least two departments to share records.</p>
        {:else}
            <!-- svelte-ignore a11y_no_noninteractive_tabindex (Keyboard scrolling must also work when every sharing rule is read only.) -->
            <div class="sharing overflow-auto" role="region" aria-label="Sharing rules" tabindex="0">
                <table class="w-full border-separate border-spacing-0 text-center text-sm" aria-label="Read access by department">
                    <thead>
                        <tr>
                            <th scope="col" class="label text-left">Record owner</th>
                            {#each data.departments as viewer (viewer.id)}
                                <th scope="col" title={viewer.name}><Dept of={viewer} /></th>
                            {/each}
                        </tr>
                    </thead>
                    <tbody>
                        {#each data.departments as owner (owner.id)}
                            <tr>
                                <th scope="row" class="text-left">
                                    <div class="flex items-center gap-2">
                                        <Dept of={owner} />
                                        {#if !may(owner.id)}<span title="Read only"><Icon name="lock" size={14} class="text-dim" /></span>{/if}
                                    </div>
                                    <p class="sub font-normal wrap-anywhere">{owner.name}</p>
                                </th>
                                {#each data.departments as viewer (viewer.id)}
                                    {#if owner.id === viewer.id}
                                        <td class="text-[13px] text-dim">Own records</td>
                                    {:else}
                                        {@const rule = ruleOf(owner.id, viewer.id)}
                                        {@const effect = effectOf(rule)}
                                        {@const disabled = !may(owner.id) || (mutual && !may(viewer.id))}
                                        {@const title = `${viewer.short} ${rule.allowed ? 'can' : 'cannot'} read ${owner.short} records. ${effect === 'default' ? 'Default rule.' : 'Custom rule.'} ${disabled ? 'Read only.' : nextAction[effect] + '.'}`}
                                        <td>
                                            <button class="inline-flex min-h-11 w-full flex-col items-center justify-center rounded-md text-[13px] enabled:hover:bg-card-hover disabled:cursor-default"
                                                {disabled} {title} aria-label={title} onclick={() => toggle(owner, viewer)}>
                                                <span class="flex items-center gap-1.5 font-semibold" class:text-success={rule.allowed} class:text-danger={!rule.allowed && effect === 'block'} class:text-muted={!rule.allowed && effect === 'default'}>
                                                    <Icon name={rule.allowed ? 'eye' : 'x'} size={16} />
                                                    {rule.allowed ? 'Allowed' : 'Blocked'}
                                                </span>
                                                <span class="text-xs text-dim">{effect === 'default' ? 'Default' : 'Custom'}</span>
                                            </button>
                                        </td>
                                    {/if}
                                {/each}
                            </tr>
                        {/each}
                    </tbody>
                </table>
            </div>
            <p class="text-[13px] text-muted">
                Select a cell to allow, block or reset access. Changes apply immediately.
                Specific rules override “All record types”, then department defaults.
            </p>
        {/if}
    </Card>
{/if}

<style>
    .sharing { scroll-padding-left: max(25%, 152px); }
    th, td {
        padding: 4px;
        min-width: 116px;
    }

    th:first-child {
        position: sticky;
        left: 0;
        z-index: 1;
        width: 25%;
        min-width: 152px;
        background: var(--card);
    }

    tbody :is(th, td) { border-top: 1px solid var(--line); }
</style>
