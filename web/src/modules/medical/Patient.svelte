<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { call, onPush } from '$lib/api.js'
    import { router } from '$lib/router.svelte.js'
    import { toast, confirm, ui } from '$lib/ui.svelte.js'
    import Icon from '$lib/components/Icon.svelte'
    import AccessEditor from '$lib/components/AccessEditor.svelte'
    import { explain, money } from './common.js'
    import FileView from './FileView.svelte'
    import ChartForm from './ChartForm.svelte'
    import Treatment from './Treatment.svelte'
    import IcuDecision from './IcuDecision.svelte'

    let { id, quick = false, run, tab, back } = $props()
    let file = $state(null), error = $state(''), dialog = $state('')
    let token = 0, opened = false, disposed = false

    async function load(page = 1, start = false) {
        if (disposed) return
        const request = ++token
        error = ''
        try {
            if (!opened) {
                await call('medical.open', { id })
                if (request !== token) return
                opened = true
            }
            const result = await call('medical.file', { id, page })
            if (request !== token) return
            if (result?.id !== id || !result.can) {
                file = null
                dialog = ''
                error = 'The file did not match the selected patient. Reopen the patient from the list.'
                return
            }
            if (!Array.isArray(result.history.rows)) result.history.rows = []
            file = result
            if (start && quick && file.can.treat) dialog = 'treatment'
        } catch (err) {
            if (request !== token) return
            file = null
            dialog = ''
            error = explain(err)
        }
    }
    function saved() {
        dialog = ''
        load()
    }
    async function settle(entry) {
        const reviewed = file
        if (!await confirm({ title: 'Record payment of ' + money(entry.bill) + '?', body: 'Mark this bill paid only if payment has already been collected. This does not move money.', confirm: 'Mark paid' })) return
        if (disposed || file !== reviewed || !file?.can.settle || router.active !== tab.key) return
        try {
            await call('medical.settle', { id, entry: entry.id })
            toast('Bill marked paid.', 'success')
            load(reviewed.history.page)
        } catch (err) { toast(explain(err), 'error') }
    }
    function keydown(e) {
        if (router.active !== tab.key || ui.dialogs || e.ctrlKey || e.altKey || e.metaKey || e.defaultPrevented || e.repeat
            || e.target.closest?.('input,textarea,select,[contenteditable]')) return
        if (e.key.toLowerCase() === 'n' && file?.can.treat) {
            e.preventDefault()
            dialog = 'treatment'
        }
    }
    $effect(() => {
        untrack(() => load(1, true))
        const refresh = () => { if (opened && file) load(file.history.page) }
        const stop = onPush('policy.changed', refresh)
        const stopIcu = onPush('medical.icu.changed', () => { if (file?.icu) refresh() })
        return () => { disposed = true; token++; stop(); stopIcu() }
    })
</script>

<svelte:window onkeydown={keydown} />

<div class="page">
    {#if error || !file}
        <header class="card head">
            <h1 class="flex-1">Patient file</h1>
            <Button variant="subtle" onclick={back}><Icon name="left" size={16} /> Back</Button>
        </header>
        {#if error}
            <p class="text-sm text-danger" role="alert">{error}</p>
            <div><Button onclick={() => load()}>Try again</Button></div>
        {:else}
            <p class="text-sm text-dim">Opening patient file…</p>
        {/if}
    {:else}
        <FileView {file} {tab} page={load} {settle} decideIcu={() => dialog = 'icu'}>
            {#snippet actions()}
                <Button variant="subtle" onclick={back}><Icon name="left" size={16} /> Back</Button>
                {#if file.can.access}<Button variant="subtle" onclick={() => dialog = 'access'}><Icon name="lock" size={16} /> Access</Button>{/if}
                {#if file.can.certify}<Button variant="subtle" onclick={() => dialog = 'paper'}>Certificate</Button>{/if}
                {#if file.can.treat}<Button onclick={() => dialog = 'treatment'}><Icon name="plus" size={16} /> Treatment</Button>{/if}
            {/snippet}
            {#snippet chartActions()}
                {#if file.can.edit}<Button variant="subtle" size="sm" onclick={() => dialog = 'edit'}>Edit details</Button>{/if}
            {/snippet}
        </FileView>
    {/if}
</div>

{#if file}
    {#if dialog === 'treatment' && file.can.treat}
        <Treatment {file} {run} onclose={() => dialog = ''} {saved} />
    {:else if (dialog === 'paper' && file.can.certify) || (dialog === 'edit' && file.can.edit)}
        <ChartForm {file} paper={dialog === 'paper'} onclose={() => dialog = ''} {saved} />
    {:else if dialog === 'access' && file.can.access}
        <AccessEditor type="patient" id={file.record} onclose={() => dialog = ''} onsaved={() => load(file.history.page)} />
    {:else if dialog === 'icu' && file.icu}
        <IcuDecision {file} onclose={() => dialog = ''} {saved} />
    {/if}
{/if}
