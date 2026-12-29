<script>
    import Icon from '$lib/components/Icon.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { autosave } from '$lib/autosave.js'

    let { attachments = $bindable(), editing = false, onchange } = $props()
    let adding = $state('')

    async function addPhoto(url) {
        if (!editing || !url || adding) return false
        if (attachments.some(a => a.url === url)) return await onchange() !== false
        if (attachments.length >= 10) return false
        adding = url
        attachments = [...attachments, { url, label: '' }]
        const pending = attachments.at(-1)
        let saved = false
        try {
            saved = await onchange() !== false
            return saved
        } finally {
            // Leave unrelated edits intact. A retry can append the pending URL once, even at the limit.
            if (!saved) attachments = attachments.filter(a => a !== pending)
            adding = ''
        }
    }
</script>

{#each attachments as a, i (a.url + i)}
    <div class="row">
        <a href={a.url} target="_blank" rel="noreferrer"><img loading="lazy" src={a.url} alt={a.label || 'Attachment'} class="size-16 rounded object-cover" /></a>
        {#if editing}
            <div class="min-w-0 flex-1" use:autosave={onchange}><TextField label="Caption {i + 1}" maxlength={60} bind:value={a.label} /></div>
            <button class="p-1 text-dim hover:text-danger" aria-label="Remove attachment {i + 1}" onclick={() => { attachments = attachments.filter((_, j) => i !== j); onchange() }}><Icon name="trash" size={14} /></button>
        {:else if a.label}
            <p class="min-w-0 break-words text-sm text-muted">{a.label}</p>
        {/if}
    </div>
{:else}
    {#if !editing}<p class="text-sm text-dim">No attachments.</p>{/if}
{/each}
{#if editing && (attachments.length < 10 || adding)}
    <ImageField purpose="court.attachment" label="Add image" size={96} onchange={addPhoto} />
{/if}
