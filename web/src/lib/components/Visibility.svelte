<script>
    // The restriction badge on record headers and rows: public, restricted or sealed. Internal shows nothing.
    import Icon from './Icon.svelte'

    let { value } = $props()

    const LOOK = {
        public: { label: 'Public', tone: 'green' },
        restricted: { label: 'Restricted', tone: 'amber', lock: true },
        sealed: { label: 'Sealed', tone: 'red', lock: true },
    }
    const look = $derived(LOOK[value])
</script>

{#if look}
    <span class="badge" style="--tone: var(--tone-{look.tone})">{#if look.lock}<Icon name="lock" size={12} />{/if}{look.label}</span>
{/if}
