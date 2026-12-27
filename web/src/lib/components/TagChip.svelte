<script>
    import Icon from './Icon.svelte'

    let { tag, small = false, onremove = null } = $props()
</script>

<span class="inline-flex items-center gap-1.5 rounded-md font-semibold text-text {small ? 'h-[22px] px-2 text-xs' : 'h-7 px-2.5 text-[13px]'}" style="background: color-mix(in srgb, {tag?.colour ?? '#868e96'} 38%, var(--card))" title={tag?.description ?? ''}>
    {#if tag?.restricted}<Icon name="lock" size={11} />{/if}
    {tag?.name ?? 'Unknown tag'}
    {#if onremove}
        <button class="-mr-1 text-muted hover:text-text" aria-label="Remove tag" onclick={onremove}><Icon name="x" size={12} /></button>
    {/if}
</span>
