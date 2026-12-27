<script>
    import { Button } from '$kit'
    import { settleConfirm, ui } from '../ui.svelte.js'
    import Modal from './Modal.svelte'
</script>

{#if ui.confirm}
    <Modal title={ui.confirm.title} width={420} onclose={() => settleConfirm(false)}>
        {#if ui.confirm.body}<p class="text-sm text-muted">{ui.confirm.body}</p>{/if}
        {#snippet footer()}
            <Button variant="subtle" onclick={() => settleConfirm(false)}>Cancel</Button>
            <Button variant={ui.confirm.danger ? 'danger' : 'filled'} onclick={() => settleConfirm(true)}>{ui.confirm.confirm}</Button>
        {/snippet}
    </Modal>
{/if}
