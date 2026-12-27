<script>
    import { open } from '$lib/router.svelte.js'

    let { bolos } = $props()
</script>

{#if bolos.length}
    <section class="alerts" aria-label="Alerts" style="--tone: var(--tone-red)">
        {#each bolos as bolo (bolo.id)}
            <button class="notice" onclick={() => open('bolo', { id: bolo.id })}><b>BOLO</b> {bolo.title}</button>
        {/each}
    </section>
{/if}

<style>
    .alerts {
        display: grid;
        flex: none;
        grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
        gap: 10px;
    }

    .notice {
        text-align: left;
    }

    button.notice:hover {
        background: oklch(from var(--tone) 0.35 calc(c * 0.6) h);
    }

    b {
        margin-right: 6px;
        color: var(--tone);
    }
</style>
