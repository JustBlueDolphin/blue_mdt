<script>
    import { Button } from '$kit'
    import Modal from '$lib/components/Modal.svelte'
    import { labels, recovery } from './access.js'
    let { dept, plan, busy, error, undo, resolve, close, commit, batch = null } = $props()
    const edits = $derived(batch?.applied ?? plan.edits)
    const denials = $derived(edits.some(c => c.own === 'deny'))
    const adminRights = $derived(edits.some(c => recovery.has(c.permission.name)))
    const relevant = $derived(new Set(edits.map(c => c.permission.name)))
    const impact = $derived(plan.impacts.filter(c => !c.change && relevant.has(c.permission.name)))
    const blocked = $derived(!batch && plan.blockers.length)
</script>

<Modal title={batch ? 'Review group changes' : 'Review changes'} width={700} draftKey={false} onclose={() => !busy && close()}>
    <div class="flex flex-wrap items-center gap-2">
        <h3 class="font-semibold wrap-anywhere">{dept.name}</h3>
        <span class="text-sm text-muted">{edits.length} {edits.length === 1 ? 'change' : 'changes'}</span>
    </div>
    {#if batch}
        <p class="text-sm text-muted">{batch.title} · {batch.skipped} locked or unchanged. This adds to the draft for review.</p>
    {/if}
    {#if error}<p role="alert" class="text-sm text-danger">{error}</p>{/if}
    {#if blocked}
        <div class="alert" role="alert">
            {#each plan.blockers.slice(0, 3) as message}<p>{message}</p>{/each}
            {#if plan.blockers.length > 3}<p>{plan.blockers.length - 3} more issues to review.</p>{/if}
        </div>
    {/if}
    {#if adminRights || denials}
        <div class="warning">
            {#if denials}<p>A denial blocks higher ranks and can limit a member’s other roles, including those in other departments.</p>{/if}
            {#if adminRights}<p>This includes administrator access. Keep an administrator who can open Management and change permissions.</p>{/if}
        </div>
    {/if}
    <section aria-label="Direct changes">
        {#each edits as cell (cell.key)}
            <div class="delta">
                <div class="min-w-0 flex-1 wrap-anywhere">
                    <strong>{cell.permission.label}</strong>
                    <p class="text-muted">{cell.role.name} · {labels[cell.change.conflict ? cell.change.current : cell.change.from]} → {labels[cell.own]}</p>
                    {#if cell.change.conflict}
                        <p class="attention">Another manager changed this rule or role. Review the current setting.</p>
                        <button class="resolve" onclick={() => resolve(cell)} disabled={busy}>Keep my change</button>
                    {/if}
                </div>
                <span class="text-[13px]" class:attention={cell.overridden}>
                    {cell.previous === cell.label ? 'Stays ' + cell.label.toLowerCase() : cell.previous + ' → ' + cell.label}
                </span>
                {#if !batch}
                    <Button variant="subtle" size="sm" disabled={busy} onclick={() => undo(cell.key)}>Undo</Button>
                {/if}
            </div>
        {/each}
    </section>
    {#if impact.length}
        <section aria-label="Inherited changes">
            <h3 class="mb-1 font-semibold">Other ranks affected</h3>
            {#each impact as cell (cell.key)}
                <div class="delta">
                    <span class="min-w-0 flex-1 wrap-anywhere">{cell.role.name} · {cell.permission.label}</span>
                    <span class:attention={!cell.allowed}>{cell.previous} → {cell.label}</span>
                </div>
            {/each}
        </section>
    {:else if !batch}
        <p class="text-sm text-muted">No other ranks gain or lose access through inheritance.</p>
    {/if}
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
    .resolve { font-size: 13px; text-decoration: underline; color: var(--tone-blue); }
</style>
