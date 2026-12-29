<script>
    import { onMount } from 'svelte'
    import { Button } from '$kit'
    import Toggle from '$lib/components/Toggle.svelte'
    import { call, errorText } from '$lib/api.js'
    import { session } from '$lib/session.svelte.js'
    import Card from '$lib/components/Card.svelte'
    import Select from '$lib/components/Select.svelte'

    let department = $state(null)
    let departments = $state([])
    let events = $state([])
    let enabled = $state([])
    let loading = $state(true)
    let saving = $state(false)
    let error = $state('')
    let message = $state('')
    let generation = 0

    const hearingText = $derived(events.find((event) => event.key === 'hearing.text'))
    const announcements = $derived(events.filter((event) => event.key !== 'hearing.text'))
    const options = $derived(session.departments.filter((d) => departments.includes(d.id)).map((d) => ({ value: d.id, label: d.name || d.short })))

    async function load() {
        const stamp = ++generation
        events = []
        loading = true
        error = ''
        message = ''
        try {
            const data = await call('announce.settings', department == null ? {} : { department })
            if (stamp !== generation) return
            departments = data.departments
            department = data.department ?? null
            events = data.events
            enabled = Array.isArray(data.enabled) ? data.enabled : []
        } catch (err) {
            if (stamp === generation) error = errorText(err)
        } finally {
            if (stamp === generation) loading = false
        }
    }

    function toggle(key, on) {
        if (saving) return
        message = ''
        enabled = on ? (enabled.includes(key) ? enabled : [...enabled, key]) : enabled.filter((k) => k !== key)
    }

    async function save() {
        if (saving || loading) return
        saving = true
        error = ''
        message = ''
        try {
            await call('announce.save', { department, enabled })
            message = 'Announcement settings saved.'
        } catch (err) {
            error = errorText(err)
        } finally {
            saving = false
        }
    }

    onMount(load)
</script>

{#snippet eventToggle(event)}
    <label class="row text-sm">
        <span class="min-w-0 flex-1">{event.label}</span>
        <Toggle checked={enabled.includes(event.key)} onchange={(v) => toggle(event.key, v)} />
    </label>
{/snippet}

<div class="page">
    <header class="card head">
        <h1 class="flex-1">Announcements</h1>
        {#if message}<p class="text-sm text-success" role="status">{message}</p>{/if}
        {#if department != null && events.length}
            <Button disabled={saving} onclick={save}>{saving ? 'Saving…' : 'Save announcements'}</Button>
        {/if}
    </header>
    {#if error}
        <p class="text-sm text-danger" role="alert">{error}</p>
        <div><Button variant="subtle" onclick={load}>Try again</Button></div>
    {/if}
    {#if loading && !departments.length}
        <p class="text-sm text-dim">Loading…</p>
    {:else if department == null}
        {#if !error}<p class="text-sm text-dim">You cannot manage announcements for any department.</p>{/if}
    {:else}
        <div class="cols">
            <div>
                <Card title="Department settings">
                    {#if departments.length > 1}
                        <Select label="Department" bind:value={department} {options} disabled={saving} onchange={load} />
                    {:else if options.length}
                        <p class="text-sm font-semibold">{options[0].label}</p>
                    {/if}
                    <p class="text-sm text-muted">Choose which events other server scripts receive from this department.</p>
                    <p class="text-sm text-muted">Restricted records leave out the details. Sealed records are never announced.</p>
                </Card>
            </div>
            {#if loading}
                <div><p class="text-sm text-dim">Loading…</p></div>
            {:else if events.length}
                <div>
                    <Card title="Announced events">
                        {#each announcements as event (event.key)}
                            {@render eventToggle(event)}
                        {/each}
                    </Card>
                </div>
                {#if hearingText}
                    <div>
                        <Card title="Hearing texts">
                            {@render eventToggle(hearingText)}
                            <p class="text-sm text-muted">LS Courts sends these texts. For restricted hearings, the message omits the time and place. Sealed hearings send no text.</p>
                        </Card>
                    </div>
                {/if}
            {/if}
        </div>
    {/if}
</div>
