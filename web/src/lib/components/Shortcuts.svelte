<script>
    import Modal from './Modal.svelte'
    import { website } from '../browser.js'
    import { session } from '../session.svelte.js'
    import { newAction } from '../actions.js'

    let { page, onclose } = $props()
    const action = $derived(newAction(page))
    const current = document.querySelector('[data-mdt-page]:not(.hidden)')
    const keys = $derived([
        ...(action ? [['N', action.title]] : []),
        ...(current?.querySelector('.search input') ? [['/', 'Search this page']] : []),
        ...(current?.querySelector('table') ? [['↑  ↓', 'Move between rows']] : []),
        ...(current?.querySelector('.ProseMirror') ? [['Ctrl S', 'Save a revision']] : []),
        ...(session.mode === 'mdt' ? [['Ctrl K', 'Search anything'], ['Alt S', 'My status and callsign'], ['Alt P', 'Pin or unpin tab']] : []),
        ['Tab / Shift Tab', 'Next or previous control'], ['Enter', 'Open or choose'],
        ...(website ? [] : [['Ctrl Tab / Ctrl Shift Tab', 'Next or previous tab'], ['Ctrl W', 'Close tab']]), ['M', 'All pages'],
        ['Drag / Esc', 'Move a tab or cancel the move'], ['Side buttons / Alt ← →', 'Go back or forward'],
        ['F6', 'Focus page'], ['?', 'Shortcuts'], ['Esc', website ? 'Close dialog or menu' : 'Close dialog or MDT'],
    ])
</script>

<Modal title="Shortcuts" {onclose}>
    <div class="flex flex-col gap-1.5">
        {#each keys as pair (pair[0])}
            <div class="row justify-between text-sm">
                <span>{pair[1]}</span><kbd class="rounded-md bg-card-hover px-2 py-0.5 text-[13px] font-semibold">{pair[0]}</kbd>
            </div>
        {/each}
    </div>
</Modal>
