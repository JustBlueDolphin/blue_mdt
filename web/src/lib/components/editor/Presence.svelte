<script>
    // Who is in the document (from the server), and who is typing (from their awareness).
    let { members = [], typing = [], me = null } = $props()

    const typingNames = $derived(members.filter((m) => typing.includes(m.cid) && m.source !== me?.source).map((m) => m.name.split(' ')[0]))
</script>

<div class="flex items-center gap-2">
    {#if typingNames.length}
        <span class="text-xs text-muted italic">{typingNames.join(', ')} {typingNames.length === 1 ? 'is' : 'are'} typing…</span>
    {/if}
    <div class="flex -space-x-1">
        {#each members as m (m.source)}
            <span
                class="grid size-6 place-items-center rounded-full text-[10px] font-bold text-[#0a0a0b] ring-2 ring-dark-7"
                class:opacity-60={!m.edit}
                style="background: {m.colour}"
                title="{m.name}{m.source === me?.source ? ' (you)' : ''}{m.edit ? '' : ', viewing'}"
            >
                {m.name
                    .split(' ')
                    .map((w) => w[0] ?? '')
                    .join('')
                    .slice(0, 2)
                    .toUpperCase()}
            </span>
        {/each}
    </div>
</div>
