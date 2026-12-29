<script>
    // A dialog over the MDT. Escape closes the top dialog first; the backdrop closes it too.
    import { onMount, tick } from 'svelte'
    import { ui } from '../ui.svelte.js'
    import { router } from '../router.svelte.js'
    import DraftNotice from './DraftNotice.svelte'
    import Icon from './Icon.svelte'

    let { title, onclose, width = 520, children, footer = null, draftKey = undefined } = $props()

    let dialog = $state()
    const previous = document.activeElement
    const controls = () => [...dialog.querySelectorAll('button, input, select, textarea, [tabindex], [contenteditable="true"], a[href]')]
        .filter(el => el.tabIndex >= 0 && !el.disabled && el.getClientRects().length)

    onMount(() => {
        ui.dialogs++
        ui.layers.push(dialog)
        tick().then(() => {
            if (!dialog || ui.layers.at(-1) !== dialog || dialog.contains(document.activeElement)) return
            const nodes = controls()
            ;(nodes.find(el => el.matches('input, textarea, select')) ?? nodes[0] ?? dialog).focus()
        })
        const node = dialog
        return () => {
            ui.dialogs--
            const top = ui.layers.at(-1) === node
            ui.layers = ui.layers.filter(el => el !== node)
            if (top && previous?.isConnected) previous.focus({ preventScroll: true })
        }
    })

    function onkeydown(event) {
        if (event.defaultPrevented || event.isComposing || ui.layers.at(-1) !== dialog) return
        if (event.key === 'Escape') {
            event.preventDefault()
            event.stopImmediatePropagation()
            onclose?.()
        } else if (event.key === 'Tab') {
            const nodes = controls()
            const i = nodes.indexOf(document.activeElement)
            if (i === -1 || (event.shiftKey ? i === 0 : i === nodes.length - 1)) {
                event.preventDefault()
                const end = event.shiftKey ? nodes.at(-1) : nodes[0]
                ;(end ?? dialog).focus()
            }
        }
    }
</script>

<svelte:window {onkeydown} />

<div class="fixed inset-0 z-40 grid grid-cols-[minmax(0,1fr)] grid-rows-[minmax(0,1fr)] place-items-center bg-[#040912cc]" role="presentation" onclick={(e) => e.target === e.currentTarget && onclose?.()}>
    <div bind:this={dialog} class="dialog card" style="width: min({width}px, calc(100% - 32px))" role="dialog" aria-modal="true" aria-label={title} tabindex="-1">
        <header>
            <h2>{title}</h2>
            <button type="button" class="top-button" aria-label="Close" onclick={() => onclose?.()}><Icon name="x" /></button>
        </header>
        {#if draftKey !== false && title !== 'Search'}
            <DraftNotice scope={draftKey ?? [router.active, title]} />
        {/if}
        <div class="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto overscroll-contain p-5">
            {@render children?.()}
        </div>
        {#if footer}
            <footer class="flex shrink-0 flex-wrap items-center justify-end gap-2 px-5 py-3">{@render footer()}</footer>
        {/if}
    </div>
</div>

<style>
    .dialog {
        max-height: calc(100% - 48px);
        border-radius: var(--radius);
        border: 1px solid var(--field-line);
        overflow: hidden;
        box-shadow: var(--frame);
    }

    .dialog > header {
        display: flex;
        flex: none;
        align-items: center;
        gap: 12px;
        padding: 10px 12px 10px 20px;
        border-bottom: 1px solid var(--line);
        background: var(--table-head);
    }

    .dialog > footer {
        border-top: 1px solid var(--line);
        background: var(--well);
    }

    .dialog h2 {
        flex: 1;
        min-width: 0;
        overflow-wrap: anywhere;
        font-size: 18px;
        font-weight: 700;
        color: var(--text);
    }
</style>
