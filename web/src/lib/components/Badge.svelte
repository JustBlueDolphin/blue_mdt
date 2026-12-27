<script>
    // A status label in its tone colour: <Badge status={REPORT_STATUS[row.status]} />
    let { status } = $props()
</script>

{#if status}<span class="badge" style="--tone: var(--tone-{status.tone})">{status.label}</span>{/if}
