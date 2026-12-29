<script>
    // Department, role and individual grants are independent ways to reach a record.
    // The server decides what may change (edit, seal, publish rights) and re-checks everything on save.
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { forgetRefs } from '../refs.js'
    import { session } from '../session.svelte.js'
    import { toast } from '../ui.svelte.js'
    import Modal from './Modal.svelte'
    import RecordPicker from './RecordPicker.svelte'

    let { type, id, onclose, onsaved = null } = $props()

    let info = $state(null)
    let error = $state(null)
    let visibility = $state('internal')
    let departments = $state([])
    let roles = $state([])
    let replaceRank = $state(false)
    let people = $state([])
    let saving = $state(false)
    const oldRank = $derived(info?.acl?.minRank)
    const needsAudience = $derived(replaceRank && !roles.length && !people.length)

    const LEVELS = [
        { value: 'public', label: 'Public', hint: 'Anyone, including the civilian portal.' },
        { value: 'internal', label: 'Internal', hint: 'Departments that may see this type of record.' },
        { value: 'restricted', label: 'Restricted', hint: 'Limit access by department, role or person.' },
        { value: 'sealed', label: 'Sealed', hint: 'Only seal holders and the people named below.' },
    ]

    $effect(() => {
        let current = true
        info = null
        error = null
        call('records.access', { type, id: String(id) })
            .then((result) => {
                if (!current) return
                info = result
                visibility = result.visibility
                departments = result.acl?.departments ?? []
                roles = result.acl?.roles ?? []
                replaceRank = false
                people = (result.acl?.people ?? []).map((cid) => ({ type: 'person', id: cid }))
            })
            .catch((err) => { if (current) error = errorText(err) })
        return () => { current = false }
    })

    const allowed = (level) =>
        info?.rights?.canEdit &&
        (level === info.visibility ||
            ((level !== 'sealed' && info.visibility !== 'sealed') || info.rights.canSeal) && (level !== 'public' || info.rights.canPublish))

    const toggle = (list, value) => (list.includes(value) ? list.filter((v) => v !== value) : [...list, value])

    async function save() {
        if (saving || needsAudience || !info?.rights?.canEdit) return
        saving = true
        try {
            const acl = { departments: replaceRank ? [] : departments, roles, people: people.map((p) => p.id) }
            if (oldRank != null) {
                if (replaceRank) acl.replaceMinRank = oldRank
                else acl.minRank = oldRank
            }
            await call('records.setAccess', {
                type,
                id: String(id),
                visibility,
                acl,
            })
            forgetRefs()
            toast('Access saved', 'success')
            onsaved?.()
            onclose?.()
        } catch (err) {
            toast(errorText(err), 'error')
        } finally {
            saving = false
        }
    }
</script>

<Modal title="Access" width={620} {onclose}>
    {#if error}
        <p class="text-sm text-danger">{error}</p>
    {:else if !info}
        <p class="text-sm text-dim">Loading…</p>
    {:else}
        {#if info.department}
            <p class="text-sm text-muted">Owned by <span class="font-semibold text-text">{info.department.name}</span></p>
        {/if}
        <fieldset>
            <legend class="label mb-1.5">Visibility</legend>
            <div class="grid grid-cols-2 gap-2">
                {#each LEVELS as level (level.value)}
                    <button class="level" class:on={visibility === level.value} aria-pressed={visibility === level.value} disabled={!allowed(level.value)} onclick={() => (visibility = level.value)}>
                        <span class="text-[15px] font-semibold">{level.label}</span>
                        <span class="text-[13px] opacity-80">{level.hint}</span>
                    </button>
                {/each}
            </div>
        </fieldset>
        {#if !replaceRank}
            <fieldset>
                <legend class="label mb-1.5">Departments</legend>
                <div class="chips self-start">
                    {#each session.departments as dept (dept.id)}
                        <button class="chip" class:on={departments.includes(dept.id)} aria-pressed={departments.includes(dept.id)} disabled={!info.rights.canEdit || oldRank != null} onclick={() => (departments = toggle(departments, dept.id))}>{dept.short}</button>
                    {/each}
                </div>
                {#if oldRank == null && visibility === 'restricted'}
                    <p class="mt-1.5 text-xs text-dim">A department includes all its eligible members. Clear the department selections to limit access by role or person.</p>
                {/if}
            </fieldset>
        {/if}
        {#if oldRank != null}
            <div class="flex flex-col items-start gap-2 text-sm text-muted">
                {#if replaceRank}
                    <p>Saving will replace the old department rule with the roles and people selected below.</p>
                {:else}
                    <p>The previous minimum rank of {oldRank} still applies to {departments.length ? 'the selected departments' : 'the owning department'}.</p>
                {/if}
                {#if info.rights.canEdit && info.canReplaceMinRank !== false}
                    <Button size="sm" variant="subtle" onclick={() => (replaceRank = !replaceRank)}>{replaceRank ? 'Keep old rule' : 'Replace with roles or people'}</Button>
                {/if}
            </div>
        {/if}
        <fieldset>
            <legend class="label mb-1.5">Roles</legend>
            <div class="chips self-start">
                {#each session.departments as dept (dept.id)}
                    {#each dept.roles as role (role.id)}
                        <button class="chip" class:on={roles.includes(role.id)} aria-pressed={roles.includes(role.id)} disabled={!info.rights.canEdit} onclick={() => (roles = toggle(roles, role.id))}>{dept.short} {role.name}</button>
                    {/each}
                {/each}
            </div>
            {#if visibility === 'restricted'}
                <p class="mt-1.5 text-xs text-dim">Members of any selected role can qualify, regardless of role priority.</p>
            {/if}
        </fieldset>
        <RecordPicker label="People" types={['person', 'officer']} multiple bind:value={people} disabled={!info.rights.canEdit} />
        {#if needsAudience}
            <p class="text-sm text-muted">Choose at least one role or person to replace the old rule.</p>
        {:else if visibility === 'restricted' && oldRank == null && !departments.length && !roles.length && !people.length && info.department}
            <p class="text-sm text-muted">With no selections, the owning department keeps access.</p>
        {/if}
    {/if}
    {#snippet footer()}
        <Button variant="subtle" onclick={onclose}>Cancel</Button>
        <Button disabled={!info?.rights?.canEdit || saving || needsAudience} onclick={save}>Save</Button>
    {/snippet}
</Modal>

<style>
    fieldset {
        min-width: 0;
    }

    .level {
        display: flex;
        flex-direction: column;
        gap: 2px;
        padding: 10px 13px;
        border-radius: var(--radius-sm);
        text-align: left;
        background: var(--surface);
    }

    .level:hover:not(:disabled, .on) {
        background: var(--surface-hover);
    }

    .level.on {
        background: var(--chosen);
        color: #fff;
    }

    .level:disabled:not(.on) {
        opacity: 0.45;
    }
</style>
