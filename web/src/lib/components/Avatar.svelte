<script>
    let { src = null, name = '', size = 40 } = $props()

    let failed = $state(false)
    const initials = $derived(
        name
            .split(/\s+/)
            .filter(Boolean)
            .slice(0, 2)
            .map((w) => w[0].toUpperCase())
            .join('') || '?',
    )

    $effect(() => {
        src
        failed = false
    })
</script>

<div class="grid flex-none place-items-center overflow-hidden rounded-lg bg-dark-5 font-bold text-muted" style="width: {size}px; height: {size}px; font-size: {size * 0.38}px">
    {#if src && !failed}
        <img {src} alt="" class="size-full object-cover" onerror={() => (failed = true)} />
    {:else}
        {initials}
    {/if}
</div>
