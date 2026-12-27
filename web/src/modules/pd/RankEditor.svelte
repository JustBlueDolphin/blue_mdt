<script>
    import { Button } from '$kit'
    import { tick } from 'svelte'
    import Icon from '$lib/components/Icon.svelte'
    import { rankError } from './common.js'

    let { titles = $bindable(), ranked = $bindable(), locked, busy } = $props()
    let fields = $state()

    async function addRank() {
        // Insert below command. The lead remains the highest rank.
        titles.splice(titles.length - 1, 0, '')
        await tick()
        fields?.querySelector('input[data-level="' + (titles.length - 1) + '"]')?.focus()
    }
</script>

<div class="levels">
    <div class="flex flex-wrap items-center justify-between gap-2">
        <label class="flex items-center gap-2 text-sm font-semibold">
            <input type="checkbox" bind:checked={ranked} disabled={busy || locked} />
            Use unit ranks
        </label>
        {#if ranked && !locked && titles.length < 10}
            <Button size="sm" variant="subtle" disabled={busy} onclick={addRank}><Icon name="plus" size={14} />Add rank</Button>
        {/if}
    </div>
    {#if ranked}
        <p class="text-[13px] text-muted">The highest rank leads the unit. Leads need certification permission to manage members.</p>
        <div class="grid gap-1.5" bind:this={fields}>
            {#each titles as _, index}
                {@const level = titles.length - index}
                <div class="rank-field">
                    <label>
                        <span>{level === titles.length ? 'Lead' : level === 1 ? 'Entry' : 'Rank ' + level}</span>
                        <input type="text" aria-label={'Rank ' + level + ' title'} data-level={level} bind:value={titles[level - 1]}
                            maxlength={40} disabled={busy} placeholder="Rank title" />
                    </label>
                    {#if !locked && titles.length > 2}
                        <button type="button" class="top-button" aria-label={'Remove rank ' + level} disabled={busy}
                            onclick={() => titles.splice(level - 1, 1)}><Icon name="x" size={15} /></button>
                    {/if}
                </div>
            {/each}
        </div>
        {#if rankError(titles)}<p role="alert" class="text-sm text-danger">{rankError(titles)}</p>{/if}
    {/if}
    <p class="text-[13px] text-muted">
        {#if locked && ranked}You can rename ranks. The number of ranks stays fixed while members hold this certification.
        {:else if locked}This certification already has holders. Create a separate unit to use ranks.
        {:else if ranked}Set 2 to 10 ranks before adding members. Rank changes leave job grades unchanged.
        {:else}Enable this for a unit with its own lead, members and trainees.{/if}
    </p>
</div>

<style>
    .levels { display: grid; gap: 9px; padding-block: 12px; border-block: 1px solid var(--line); }
    .rank-field, .rank-field label { display: flex; align-items: center; gap: 8px; min-width: 0; }
    .rank-field label { flex: 1; font-size: 14px; }
    .rank-field span { width: 52px; color: var(--text-muted); }
    .rank-field input { flex: 1; min-width: 0; height: 34px; padding: 0 10px; }
    .rank-field button { width: 30px; height: 30px; }
</style>
