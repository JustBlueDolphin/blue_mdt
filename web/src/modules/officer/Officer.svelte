<script>
    import { Button } from '$kit'
    import { website } from '$lib/browser.js'
    import { call, errorText, onPush } from '$lib/api.js'
    import { config } from '$lib/config.js'
    import { ago } from '$lib/format.js'
    import { getPage } from '$lib/registry.js'
    import { open, setTitle } from '$lib/router.svelte.js'
    import { can, session } from '$lib/session.svelte.js'
    import { toast } from '$lib/ui.svelte.js'
    import Avatar from '$lib/components/Avatar.svelte'
    import Backlinks from '$lib/components/Backlinks.svelte'
    import LazyPage from '$lib/components/LazyPage.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import Dept from '$lib/components/Dept.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import Revisions from '$lib/components/Revisions.svelte'
    import StatusPicker from '$lib/components/StatusPicker.svelte'
    import StatusPill from '$lib/components/StatusPill.svelte'
    import TextField from '$lib/components/TextField.svelte'

    const loadEditor = () => import('$lib/components/editor/Editor.svelte')

    let { params = {}, tab } = $props()

    let profile = $state(null)
    let error = $state(null)
    let callsign = $state('')
    let saving = $state(false)
    let history = $state(false)
    let request = 0
    const notes = $derived(profile && !profile.identityOnly && can('officers.view'))

    async function load() {
        const id = ++request
        try {
            const next = await call('officer.profile', params.citizenid ? { citizenid: params.citizenid } : {})
            if (id !== request) return
            // Any unit's status change reloads this page: a callsign being typed stays.
            if (next.citizenid !== profile?.citizenid || next.callsign !== profile.callsign) callsign = next.callsign ?? ''
            profile = next
            error = null
            setTitle(tab.key, profile.self ? 'My profile' : profile.name, `${profile.citizenid} - Staff`)
        } catch (err) {
            if (id !== request) return
            profile = null
            history = false
            error = errorText(err)
        }
    }

    $effect(() => {
        session.generation
        params.citizenid
        profile = null
        history = false
        error = null
        load()
    })

    $effect(() => onPush('units.changed', () => profile && !profile.self && load()))
    $effect(() => onPush('management.changed', load))

    $effect(() => {
        if (profile?.self && profile.callsign !== session.me?.callsign) {
            if (callsign === (profile.callsign ?? '')) callsign = session.me?.callsign ?? ''
            profile.callsign = session.me?.callsign
        }
    })

    async function update(fields) {
        if (saving || !profile || profile.identityOnly) return
        const generation = session.generation
        const who = profile.citizenid
        saving = true
        try {
            const saved = await call('officer.update', { ...(profile.self ? {} : { citizenid: profile.citizenid }), ...fields })
            if (generation !== session.generation || profile?.citizenid !== who || profile.identityOnly) return
            profile.callsign = saved.callsign
            profile.photo = saved.photo
            if (fields.callsign === callsign) callsign = saved.callsign ?? ''
            if (profile.self) {
                session.me.callsign = saved.callsign
                session.me.photo = saved.photo
            }
            toast('Saved', 'success')
        } catch (err) {
            toast(errorText(err), 'error')
        } finally {
            saving = false
        }
    }
</script>

<div class="page">
    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button onclick={load}>Try again</Button></div>
    {:else if !profile}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        <header class="card head">
            <Avatar src={profile.photo} name={profile.name} size={52} />
            <div class="min-w-0 flex-1 basis-64">
                <h1 class="truncate" title={profile.name}>{profile.name}</h1>
                <div class="facts">
                    <StatusPill value={profile.self && !profile.identityOnly ? session.me?.status : profile.status} />
                    {#if profile.callsign}<span class="font-semibold">{profile.callsign}</span>{/if}
                    <span>{profile.citizenid}</span>
                    <span>{profile.online ? 'Online' : profile.lastSeen ? `Last seen ${ago(profile.lastSeen)}` : 'Last seen unknown'}</span>
                </div>
            </div>
            {#if profile.can.training && getPage('pd')}
                <Button variant="subtle" onclick={() => open('pd', { citizenid: profile.citizenid })}>PD file</Button>
            {:else if profile.can.training && getPage('staff')}
                <Button variant="subtle" onclick={() => open('staff', { citizenid: profile.citizenid })}>Training file</Button>
            {/if}
            {#if !website && profile.can.status && session.me?.onduty}
                <div class="flex max-w-full flex-wrap items-center gap-3">
                    <span class="label">My status</span>
                    <div class="w-[600px] max-w-full"><StatusPicker /></div>
                </div>
            {/if}
        </header>

        {#if profile.identityOnly}
            <p class="text-sm text-muted">{website ? 'Go on duty in game to see your full profile.' : 'Go on duty to see your full profile or change your status.'}</p>
        {:else}
        <div class="cols">
            <div>
                <Card title="Identity">
                    <ImageField label="Photo" size={104} purpose="officer.photo" value={profile.photo} disabled={!profile.can.photo || saving}
                        onchange={(url) => update({ photo: url ?? '' })} />
                    {#if profile.can.callsign}
                        <div class="flex items-end gap-2">
                            <TextField label="Callsign" bind:value={callsign} maxlength={config.callsignLength} class="flex-1" onenter={() => update({ callsign })} />
                            <Button size="sm" disabled={saving || callsign === (profile.callsign ?? '')} onclick={() => update({ callsign })}>Save</Button>
                        </div>
                    {/if}
                </Card>
                <Card title="Departments" count={profile.departments.length}>
                    {#each profile.departments as dept (dept.id)}
                        <div class="row">
                            <div class="min-w-0 flex-1">
                                <p class="text-sm font-semibold wrap-anywhere">{dept.name}</p>
                                <p class="sub"><Dept of={dept} /><span>{dept.role ?? 'Member'}</span></p>
                            </div>
                            {#if dept.active}<Badge status={{ label: 'On duty', tone: 'green' }} />{/if}
                        </div>
                    {:else}
                        <p class="text-sm text-dim">No department memberships.</p>
                    {/each}
                </Card>
            </div>
            {#if notes}
                <div>
                    <Card title="Notes" class="fill">
                        {#snippet actions()}
                            <button class="label px-1 hover:text-text" onclick={() => (history = true)}>Text history</button>
                        {/snippet}
                        <LazyPage load={loadEditor} owner={tab.key} doc="officer.notes" id={profile.citizenid} minHeight={180} class="flex-1"
                            placeholder="Training, commendations and other notes. @ names a person, # links a record." />
                    </Card>
                </div>
                <div><Backlinks type="officer" id={profile.citizenid} /></div>
            {/if}
        </div>
        {/if}
    {/if}
</div>

{#if history && notes}<Revisions type="officer.notes" id={profile.citizenid} onclose={() => (history = false)} />{/if}

<style>
    /* Keep the live session and its permission changes when a reader has no editing tools. */
    .page :global(.paper:has([contenteditable="false"]):not(:has([contenteditable="true"]))) {
        background: none;
    }
</style>
