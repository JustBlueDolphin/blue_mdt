<script>
    // A document, read only: the server's sanitised render with reference chips resolved for this viewer.
    //   <DocView doc="report.body" id={12} />      loads docs.render (or docs.public in the civilian portal)
    //   <DocView html={revision.snapshot.html} />  renders given HTML (it must come from the server render)
    import { mount, unmount } from 'svelte'
    import { call, errorText } from '../api.js'
    import { session } from '../session.svelte.js'
    import RefChip from './RefChip.svelte'

    let { doc = null, id = null, html = null, empty = 'Nothing written yet.', class: className = '' } = $props()

    let loaded = $state(null)
    let error = $state(null)
    let element = $state()

    $effect(() => {
        if (html !== null || !doc || id === null) return
        let live = true
        loaded = null
        error = null
        call(session.mode === 'public' ? 'docs.public' : 'docs.render', { doc, id: String(id) })
            .then((result) => live && (loaded = result?.html ?? ''))
            .catch((err) => live && (error = errorText(err)))
        return () => (live = false)
    })

    const content = $derived(html ?? loaded)

    // Chips are empty spans in stored HTML; mount a RefChip into each.
    $effect(() => {
        if (!element || content === null) return
        const chips = [...element.querySelectorAll('span[data-ref-type]')].map((span) =>
            mount(RefChip, { target: span, props: { type: span.dataset.refType, id: span.dataset.refId } }),
        )
        return () => chips.forEach((chip) => unmount(chip))
    })
</script>

<div class="doc {className}">
    {#if error}
        <p class="text-sm text-danger">{error}</p>
    {:else if content === null}
        <p class="text-sm text-dim">Loading…</p>
    {:else if content === ''}
        <p class="text-sm text-dim">{empty}</p>
    {:else}
        <div bind:this={element}>{@html content}</div>
    {/if}
</div>
