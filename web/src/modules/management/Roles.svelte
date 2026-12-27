<script>
    // Roles of one department: rank order, the job grades that carry them, and roles given to single people.
    // Below super-admin, only roles ranked strictly below the editor's own highest role here can be changed.
    import { Button } from '$kit'
    import Card from '$lib/components/Card.svelte'
    import Icon from '$lib/components/Icon.svelte'
    import Badge from '$lib/components/Badge.svelte'
    import Setting from './Setting.svelte'
    import ColourField from './ColourField.svelte'
    import { ago } from '$lib/format.js'
    import { open } from '$lib/router.svelte.js'
    import { confirm } from '$lib/ui.svelte.js'
    import Modal from '$lib/components/Modal.svelte'
    import Pagination from '$lib/components/Pagination.svelte'
    import Select from '$lib/components/Select.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import GuideTitle from '$lib/components/GuideTitle.svelte'
    import { explain, mcall, save } from './api.js'

    let { overview, dept = null, version = 0 } = $props()

    let editing = $state(null)
    let grading = $state(null)
    let members = $state(null)
    let membersPage = $state(1)
    const PER_PAGE = 25
    let membersError = $state(null)
    let grant = $state({ citizenid: '', role: null })
    let busy = $state(false)

    const roles = $derived([...(dept?.roles ?? [])].sort((a, b) => b.rank - a.rank || a.id - b.id))
    const gradeLabel = (job) => overview.jobs.find((j) => j.name === job)?.label ?? job
    const roleOptions = $derived(roles.map((r) => ({ value: r.id, label: `${r.name} (rank ${r.rank})` })))
    const myRank = $derived(overview.superadmin ? Infinity : (dept?.rank ?? -1))
    const reach = (role) => overview.superadmin || role.rank < myRank
    const rankOk = (rank) => rank !== '' && Number(rank) >= 0 && (overview.superadmin || Number(rank) < myRank)

    async function loadMembers() {
        if (!dept) return
        try {
            members = await mcall('management.members', { department: dept.id, page: membersPage, perPage: PER_PAGE })
            // A page emptied by removals falls back to the last page that has rows.
            if (members.rows.length === 0 && membersPage > 1 && members.total > 0) {
                membersPage = Math.ceil(members.total / PER_PAGE)
                members = await mcall('management.members', { department: dept.id, page: membersPage, perPage: PER_PAGE })
            }
            membersError = null
        } catch (err) {
            membersError = explain(err)
        }
    }

    $effect(() => {
        version
        membersPage
        dept?.id
        loadMembers()
    })

    let shownDept = null
    $effect(() => {
        if (dept?.id !== shownDept) {
            shownDept = dept?.id
            membersPage = 1
        }
    })

    async function saveRole() {
        busy = true
        const { id, name, rank, colour, admin } = editing
        const done = await save('management.role.save', { id, department: dept.id, name, rank: Number(rank), colour: colour || '', admin }, id ? 'Role saved' : 'Role created')
        busy = false
        if (done) editing = null
    }

    async function removeRole(role) {
        const ok = await confirm({ title: `Delete ${role.name}?`, body: 'Everyone with this role will lose it. Its permissions and links to job grades will also be removed.', confirm: 'Delete', danger: true })
        if (ok) await save('management.role.delete', { id: role.id }, 'Role deleted')
    }

    function openGrades(role) {
        const set = {}
        // Grades of a job the department no longer has are not shown, and the server refuses to save them.
        for (const { job, grade } of role.grades) if (dept.jobs.some((j) => j.job === job)) set[`${job}:${grade}`] = true
        grading = { role, set }
    }

    const gradesOf = (job) => {
        const info = overview.jobs.find((j) => j.name === job.job)
        const list = info?.grades.length ? info.grades : Array.from({ length: 11 }, (_, level) => ({ level, name: String(level) }))
        return list.filter((g) => g.level >= job.minGrade)
    }

    async function saveGrades() {
        busy = true
        const grades = Object.keys(grading.set).filter((k) => grading.set[k]).map((k) => {
            const at = k.lastIndexOf(':')
            return { job: k.slice(0, at), grade: Number(k.slice(at + 1)) }
        })
        const done = await save('management.role.grades', { id: grading.role.id, grades }, 'Grades saved')
        busy = false
        if (done) grading = null
    }

    async function give() {
        if (busy || !grant.role || !grant.citizenid.trim()) return
        busy = true
        const done = await save('management.members.grant', { role: grant.role, citizenid: grant.citizenid.trim().toUpperCase() }, 'Role given')
        busy = false
        if (done) grant = { citizenid: '', role: grant.role }
    }

    async function revoke(row) {
        const ok = await confirm({ title: `Remove ${row.roleName} from ${row.name}?`, confirm: 'Remove role', danger: true })
        if (ok) await save('management.members.revoke', { role: row.role, citizenid: row.citizenid }, 'Role taken away')
    }
</script>

{#if !dept}
    <p class="text-sm text-dim">Create a department first.</p>
{:else}
    <div class="cols">
        <div>
            <Card title="Individual roles" count={members?.total ?? null}>
                <p class="text-[13px] text-muted">These roles are in addition to the ones people get from their job grade.</p>
                {#if dept.can.assign}
                    <TextField label="Citizen ID" bind:value={grant.citizenid} maxlength={16} onenter={give} />
                    <div class="flex items-end gap-2">
                        <Select label="Role" bind:value={grant.role} options={roleOptions.filter((o) => reach(roles.find((r) => r.id === o.value)))} placeholder="Choose a role" class="flex-1" />
                        <Button size="sm" disabled={busy || !grant.role || !grant.citizenid.trim()} onclick={give}>Give role</Button>
                    </div>
                {/if}
                {#if membersError}
                    <p class="text-sm text-danger" role="alert">{membersError}</p>
                    <div><Button size="sm" variant="subtle" onclick={loadMembers}>Try again</Button></div>
                {:else if !members}
                    <p class="text-sm text-dim">Loading…</p>
                {:else if members.total === 0}
                    <p class="text-sm text-dim">No one has an individual role yet.</p>
                {:else}
                    {#each members.rows as row (`${row.role}:${row.citizenid}`)}
                        <div class="row">
                            <button class="min-w-0 flex-1 text-left wrap-anywhere hover:underline" onclick={() => open('officer', { citizenid: row.citizenid })}>
                                <span class="text-sm font-semibold">{row.name}</span>
                                <span class="sub"><span>{row.citizenid}</span><span class="font-semibold text-muted">{row.roleName}</span></span>
                                <span class="sub">{#if row.grantedBy}<span>Given by {row.grantedBy}</span>{/if}{#if row.at}<span>{ago(row.at)}</span>{/if}</span>
                            </button>
                            {#if dept.can.assign && reach(roles.find((r) => r.id === row.role) ?? { rank: Infinity })}
                                <Button variant="danger" size="sm" onclick={() => revoke(row)}>Remove role</Button>
                            {/if}
                        </div>
                    {/each}
                    {#if members.total > PER_PAGE}
                        <Pagination page={membersPage} perPage={PER_PAGE} total={members.total} onchange={(p) => (membersPage = p)} />
                    {/if}
                {/if}
            </Card>
        </div>

        <div class="wide">
            <Card title="Roles" count={roles.length}>
                {#snippet actions()}
                    {#if dept.can.roles && (overview.superadmin || myRank > 0)}
                        <Button variant="subtle" size="sm" onclick={() => (editing = { id: null, name: '', rank: Math.max(0, Math.min(roles[0] ? roles[0].rank + 1 : 0, myRank - 1)), colour: '', admin: false })}><Icon name="plus" size={15} /> New role</Button>
                    {/if}
                {/snippet}
                <p class="text-[13px] text-muted">Higher ranks inherit permissions from lower ranks. Administrators have every permission unless it’s denied.</p>
                {#each roles as role (role.id)}
                    <div class="row flex-wrap">
                        <span class="w-14 text-[13px] text-muted">Rank {role.rank}</span>
                        <div class="min-w-0 flex-1 basis-32 wrap-anywhere">
                            <div class="flex flex-wrap items-center gap-2">
                                {#if role.colour}<span class="size-2 rounded-full" style:background={role.colour}></span>{/if}
                                <span class="text-[15px] font-semibold">{role.name}</span>
                                {#if role.admin}<Badge status={{ label: 'Administrator', tone: 'blue' }} />{/if}
                            </div>
                            <p class="sub">
                                {#each role.grades as g}
                                    <span>{gradeLabel(g.job)} grade {g.grade} ({g.job})</span>
                                {:else}
                                    <span>No job grades assigned. Give this role individually.</span>
                                {/each}
                            </p>
                        </div>
                        {#if dept.can.roles && reach(role)}
                            <div class="flex items-center gap-1">
                                <Button variant="subtle" size="sm" onclick={() => openGrades(role)}>Grades</Button>
                                <Button variant="subtle" size="sm" onclick={() => (editing = { id: role.id, name: role.name, rank: role.rank, colour: role.colour ?? '', admin: role.admin })}>Edit</Button>
                                <Button variant="danger" size="sm" onclick={() => removeRole(role)}>Delete</Button>
                            </div>
                        {:else if dept.can.roles}
                            <span class="text-[13px] text-dim">{role.rank === myRank ? 'Your rank' : 'Above your rank'}</span>
                        {/if}
                    </div>
                {:else}
                    <p class="text-sm text-dim">No roles yet. Create a role to set its permissions.</p>
                {/each}
            </Card>
        </div>
    </div>
{/if}

{#if editing}
    <Modal title={editing.id ? 'Edit role' : 'New role'} width={460} onclose={() => (editing = null)}>
        <TextField label="Name" bind:value={editing.name} maxlength={48} />
        <GuideTitle department={dept} taken={roles.filter(r => r.id !== editing.id).map(r => r.name)} onchoose={title => editing.name = title} />
        <div class="flex gap-3">
            <TextField class="flex-1" label="Rank" type="number" bind:value={editing.rank} hint={overview.superadmin ? 'Higher ranks inherit permissions from lower ranks.' : `Choose a rank below your own (${myRank}).`} />
            <ColourField bind:value={editing.colour} />
        </div>
        <Setting label="Administrator" checked={editing.admin} onchange={(v) => (editing.admin = v)} />
        <p class="text-[13px] text-muted">Administrators have every permission unless it’s denied.</p>
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (editing = null)}>Cancel</Button>
            <Button disabled={busy || !editing.name.trim() || !rankOk(editing.rank)} onclick={saveRole}>{editing.id ? 'Save changes' : 'Create role'}</Button>
        {/snippet}
    </Modal>
{/if}

{#if grading}
    <Modal title="Grades for {grading.role.name}" width={560} onclose={() => (grading = null)}>
        {#if dept.jobs.length === 0}
            <p class="text-sm text-dim">Add a job under Department before choosing grades.</p>
        {:else}
            <p class="text-sm text-muted">Select every job grade that should get this role automatically.</p>
        {/if}
        {#each dept.jobs as job (job.job)}
            <fieldset class="part">
                <legend class="label mb-2">{gradeLabel(job.job)}</legend>
                <div class="flex flex-wrap gap-2">
                    {#each gradesOf(job) as g (g.level)}
                        {@const key = `${job.job}:${g.level}`}
                        <button class="chip h-auto! min-h-7 whitespace-normal! wrap-anywhere" class:on={grading.set[key]} aria-pressed={!!grading.set[key]} onclick={() => (grading.set[key] = !grading.set[key])}>{g.name} ({g.level})</button>
                    {:else}
                        <span class="text-sm text-dim">No grades meet the minimum for this job.</span>
                    {/each}
                </div>
            </fieldset>
        {/each}
        {#snippet footer()}
            <Button variant="subtle" onclick={() => (grading = null)}>Cancel</Button>
            <Button disabled={busy} onclick={saveGrades}>Save grades</Button>
        {/snippet}
    </Modal>
{/if}
