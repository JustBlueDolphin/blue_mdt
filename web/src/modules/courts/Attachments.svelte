<script>
    import Icon from '$lib/components/Icon.svelte'
    import ImageField from '$lib/components/ImageField.svelte'
    import TextField from '$lib/components/TextField.svelte'
    import { autosave } from '$lib/autosave.js'

    let { attachments = $bindable(), editing = false, onchange } = $props()
    let photo = $state(null)

    function addPhoto(url) {
        if (url && attachments.length < 10) {
            attachments = [...attachments, { url, label: '' }]
            onchange()
        }
        photo = null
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
{#if editing && attachments.length < 10}
    <ImageField purpose="court.attachment" label="Add image" size={96} bind:value={photo} onchange={addPhoto} />
{/if}
