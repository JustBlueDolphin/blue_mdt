<script>
    import { Button } from '$kit'
    import Modal from '$lib/components/Modal.svelte'
    import { labels, recovery } from './access.js'
    let { dept, plan, busy, error, undo, resolve, close, commit, batch = null } = $props()
    const edits = $derived(batch?.applied ?? plan.edits)
    const denials = $derived(edits.some(c => c.own === 'deny'))
    const adminRights = $derived(edits.some(c => recovery.has(c.permission.name)))
    const baseRole = $derived(edits.find(c => c.role.defaultRole)?.role)
    const roleCount = $derived(new Set(edits.map(c => c.role.id)).size)
    const blocked = $derived(!batch && plan.blockers.length)
</script>

<Modal title={batch ? 'Review group changes' : 'Review changes'} width={700} draftKey={false} onclose={() => !busy && close()}>
    <div class="flex flex-wrap items-center gap-2">
        <h3 class="font-semibold wrap-anywhere">{dept.name}</h3>
        <span class="text-sm text-muted">{edits.length} {edits.length === 1 ? 'change' : 'changes'}{roleCount > 1 ? ' across ' + roleCount + ' roles' : ''}</span>
    </div>
    {#if batch}
        <p class="text-sm text-muted">{batch.title} · {batch.skipped} skipped. Add these changes to your draft before saving.</p>
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#if blocked}
        <div class="alert" role="alert">
            {#each plan.blockers.slice(0, 3) as message}<p>{message}</p>{/each}
            {#if plan.blockers.length > 3}<p>{plan.blockers.length - 3} more issues to review.</p>{/if}
        </div>
    {/if}
    {#if adminRights || denials || baseRole}
        <div class="warning">
            {#if baseRole}<p>{baseRole.name} is the department base role. These changes affect everyone who receives it.</p>{/if}
            {#if denials}<p>A denial overrides allowances from Everyone and the member’s other roles.</p>{/if}
            {#if adminRights && plan.needsAdmin}
                <p>No administrator role can currently open Management and change permissions. A super-admin can set one up and assign it to an employee.</p>
            {:else if adminRights}
                <p>Keep an administrator who can open Management and change permissions.</p>
            {/if}
        </div>
    {/if}
    <section aria-label="Direct changes">
        {#each edits as cell (cell.key)}
            <div class="delta">
                <div class="min-w-0 flex-1 wrap-anywhere">
                    <strong>{cell.permission.label || cell.permission.name}</strong>
                    <p class="text-muted">{cell.role.name} · {labels[cell.change.conflict ? cell.change.current : cell.change.from]} → {labels[cell.own]}</p>
                    {#if cell.change.conflict}
                        <p class="attention">Another manager changed this rule or role. Review the current setting.</p>
                        <button class="resolve" onclick={() => resolve(cell)} disabled={busy}>Keep my change</button>
                    {/if}
                </div>
                <span class="text-[13px]" class:attention={cell.state === 'denied'}>
                    {cell.previous === cell.label ? 'Stays ' + cell.label.toLowerCase() : cell.previous + ' → ' + cell.label}
                </span>
                {#if !batch}
                    <Button variant="subtle" size="sm" disabled={busy} onclick={() => undo(cell.key)}>Undo</Button>
                {/if}
            </div>
        {/each}
    </section>
    <p class="text-sm text-muted">The result shown is for each role. A member’s other roles and record restrictions also apply.</p>
    {#snippet footer()}
        <Button variant="subtle" disabled={busy} onclick={close}>{batch ? 'Cancel' : 'Keep editing'}</Button>
        <Button disabled={busy || !edits.length || !!blocked} onclick={commit}>
            {busy ? 'Saving…' : batch ? 'Add to draft' : 'Save changes'}
        </Button>
    {/snippet}
</Modal>

<style>
    .delta { display: flex; align-items: center; flex-wrap: wrap; gap: 6px 14px; padding: 10px 0; border-top: 1px solid var(--line); font-size: 14px; }
    .delta > div { flex-basis: 200px; }
    .alert, .warning { border-left: 3px solid currentColor; padding: 7px 12px; font-size: 14px; background: var(--well); }
    .alert { color: var(--tone-red); }
    .warning, .attention { color: var(--tone-amber); }
    .resolve { font-size: 13px; text-decoration: underline; color: var(--tone-amber); padding: 4px 0; }
    .warning p + p { margin-top: 4px; }
</style>
