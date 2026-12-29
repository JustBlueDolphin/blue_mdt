<script>
    // A unit's status: <StatusPill value={unit.status} />
    import { status } from '../format.js'
    import Badge from './Badge.svelte'

    let { value } = $props()
</script>

<span class="unit-state" data-radio={value}><Badge status={status(value)} /></span>
