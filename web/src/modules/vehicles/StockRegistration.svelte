<!-- Made with AI. This preview has no MDT record or VIN actions. -->
<script>
    import RefChip from '$lib/components/RefChip.svelte'
    let { registration } = $props()
</script>

<section class="card pb-4" aria-label="Qbox registration">
    <header class="flex flex-wrap items-center gap-3 px-4 py-2">
        <h2 class="font-semibold">{registration.plate}</h2>
        <span class="text-sm">{registration.model}</span>
        <span class="ml-auto label">Read only</span>
    </header>
    <div class="mt-3 px-4 flex flex-wrap items-center gap-2 text-sm">
        <span class="text-muted">Registered owner</span>
        {#if registration.owner}<RefChip type="person" id={registration.owner} />{:else}No owner listed{/if}
    </div>
    <p class="mt-3 px-4 text-sm text-muted">Qbox registration only. VIN, theft status and vehicle history are unavailable.</p>
</section>
