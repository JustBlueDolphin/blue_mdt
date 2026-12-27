<script>
    import Badge from '$lib/components/Badge.svelte'
    import { classOf, money } from './util.js'

    let { charge, change = null } = $props()
</script>

<span class="min-w-0 flex-1 wrap-anywhere">
    <span class="text-sm font-semibold"><span class="mr-2 text-muted tabular-nums">{charge.code}</span>{charge.title}</span>
    <span class="sub tabular-nums">
        <Badge status={classOf(charge.class)} />
        <span>{money(charge.fine)}</span>
        <span>{charge.jail ?? 0} {charge.jail === 1 ? 'month' : 'months'}</span>
        <span>{charge.points ?? 0} {charge.points === 1 ? 'point' : 'points'}</span>
    </span>
</span>
{#if change}<Badge status={change} />{/if}
