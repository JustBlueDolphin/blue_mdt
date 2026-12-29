<script>
    // A reference to a person or record. Shows the title the viewer may see, "Restricted" otherwise, and opens
    // the record's page when clicked.
    import { openRecord, resolveRef } from '../refs.js'
    import { recordType, session } from '../session.svelte.js'
    import Icon from './Icon.svelte'

    let { type, id, title = null } = $props()

    let info = $state(null)
    const def = $derived(recordType(type))

    $effect(() => {
        session.generation
        info = null
        let live = true
        resolveRef(type, id).then((result) => live && (info = result))
        return () => (live = false)
    })

    const text = $derived(info?.restricted ? 'Restricted' : info?.missing ? `${def?.label ?? type} ${id}` : (info?.title ?? '…'))
</script>

<button
    type="button"
    class="ref"
    class:restricted={info?.restricted}
    title={info?.subtitle ?? ''}
    disabled={info?.restricted || !def?.route}
    onclick={() => openRecord(type, id)}
>
    <Icon name={info?.restricted ? 'lock' : (def?.icon ?? (def?.prefix === '@' ? 'at' : 'hash'))} size={13} />
    <span>{text}</span>
</button>

<style>
    .ref {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        max-width: 100%;
        padding: 2px 9px 2px 7px;
        border-radius: 6px;
        vertical-align: baseline;
        background: var(--chosen);
        color: var(--text);
        font-size: 0.95em;
        font-weight: 600;
        line-height: 1.5;
        white-space: nowrap;
    }

    .ref :global(svg) {
        flex: none;
        color: var(--text-muted);
    }

    .ref span {
        overflow: hidden;
        text-overflow: ellipsis;
    }

    .ref:hover:not(:disabled) {
        background: var(--neutral);
    }

    .ref:disabled {
        cursor: default;
    }

    .restricted {
        background: none;
        color: var(--text-dim);
    }

    .restricted :global(svg) {
        color: inherit;
    }
</style>
