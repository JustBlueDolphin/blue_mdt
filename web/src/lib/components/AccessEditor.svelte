<script>
    // Who may see one record: visibility, departments, minimum rank, roles and named people.
    // The server decides what may change (edit, seal, publish rights) and re-checks everything on save.
    import { Button } from '$kit'
    import { call, errorText } from '../api.js'
    import { forgetRefs } from '../refs.js'
    import { session } from '../session.svelte.js'
    import { toast } from '../ui.svelte.js'
    import Field from './Field.svelte'
    import Modal from './Modal.svelte'
    import RecordPicker from './RecordPicker.svelte'

    let { type, id, onclose, onsaved = null } = $props()

    let info = $state(null)
    let error = $state(null)
    let visibility = $state('internal')
    let departments = $state([])
    let roles = $state([])
    let minRank = $state('')
    let people = $state([])
    let saving = $state(false)

    const LEVELS = [
        { value: 'public', label: 'Public', hint: 'Anyone, including the civilian portal.' },
        { value: 'internal', label: 'Internal', hint: 'Departments that may see this type of record.' },
        { value: 'restricted', label: 'Restricted', hint: 'Only the departments, ranks, roles and people below.' },
        { value: 'sealed', label: 'Sealed', hint: 'Only seal holders and the people named below.' },
    ]

    $effect(() => {
        call('records.access', { type, id: String(id) })
            .then((result) => {
                info = result
                visibility = result.visibility
                departments = result.acl?.departments ?? []
                roles = result.acl?.roles ?? []
                minRank = result.acl?.minRank ?? ''
                people = (result.acl?.people ?? []).map((cid) => ({ type: 'person', id: cid }))
            })
            .catch((err) => (error = errorText(err)))
    })

    const allowed = (level) =>
        info?.rights?.canEdit &&
        (level === info.visibility ||
            ((level !== 'sealed' && info.visibility !== 'sealed') || info.rights.canSeal) && (level !== 'public' || info.rights.canPublish))

    const toggle = (list, value) => (list.includes(value) ? list.filter((v) => v !== value) : [...list, value])

    async function save() {
        saving = true
        try {
            await call('records.setAccess', {
                type,
                id: String(id),
                visibility,
                acl: { departments, roles, minRank: minRank === '' ? null : Number(minRank), people: people.map((p) => p.id) },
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
        <Field label="Visibility">
            <div class="grid grid-cols-2 gap-2">
                {#each LEVELS as level (level.value)}
                    <button class="level" class:on={visibility === level.value} disabled={!allowed(level.value)} onclick={() => (visibility = level.value)}>
                        <span class="text-[15px] font-semibold">{level.label}</span>
                        <span class="text-[13px] opacity-80">{level.hint}</span>
                    </button>
                {/each}
            </div>
        </Field>
        <Field label="Departments" hint="Restricted: who may see it. Leave empty for the owning department.">
            <div class="chips self-start">
                {#each session.departments as dept (dept.id)}
                    <button class="chip" class:on={departments.includes(dept.id)} disabled={!info.rights.canEdit} onclick={() => (departments = toggle(departments, dept.id))}>{dept.short}</button>
                {/each}
            </div>
        </Field>
        <Field label="Minimum rank" hint="Members of those departments below this rank can't see it.">
            <input class="h-9 w-28 px-3 text-sm" type="number" min="0" bind:value={minRank} disabled={!info.rights.canEdit} />
        </Field>
        <Field label="Roles">
            <div class="chips self-start">
                {#each session.departments.filter((d) => departments.length === 0 || departments.includes(d.id)) as dept (dept.id)}
                    {#each dept.roles as role (role.id)}
                        <button class="chip" class:on={roles.includes(role.id)} disabled={!info.rights.canEdit} onclick={() => (roles = toggle(roles, role.id))}>{dept.short} {role.name}</button>
                    {/each}
                {/each}
            </div>
        </Field>
        <RecordPicker label="People" types={['person', 'officer']} multiple bind:value={people} disabled={!info.rights.canEdit} />
    {/if}
    {#snippet footer()}
        <Button variant="subtle" onclick={onclose}>Cancel</Button>
        <Button disabled={!info?.rights?.canEdit || saving} onclick={save}>Save</Button>
    {/snippet}
</Modal>

<style>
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
