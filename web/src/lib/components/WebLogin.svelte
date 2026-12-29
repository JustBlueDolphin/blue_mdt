<script>
    import { Button } from '$kit'
    import Field from './Field.svelte'
    import Icon from './Icon.svelte'

    let { info = null, busy = false, error = '', onpair, onselect, onretry, onsignout } = $props()

    let value = $state('')
    const compact = text => text.replace(/[\s-]/g, '')
    const grouped = text => text.match(/.{1,4}/g)?.join('-') ?? ''
    const code = $derived(compact(value))
    const invalid = $derived(!/^[a-z0-9]{0,12}$/i.test(code))
    const ready = $derived(!invalid && code.length === 12)

    function formatCode(event) {
        const field = event.currentTarget
        value = field.value
        // Leave a malformed paste editable instead of silently submitting part of it.
        if (event.isComposing || invalid) return
        const caret = grouped(compact(value.slice(0, field.selectionStart))).length
        value = grouped(code.toUpperCase())
        field.value = value
        field.setSelectionRange(caret, caret)
    }

    function pair(event) {
        event.preventDefault()
        if (busy || !ready) return
        const submitted = code.toUpperCase()
        value = ''
        onpair(submitted)
    }
</script>

<svelte:window onpagehide={() => value = ''} />

<div class="fixed inset-0 flex flex-col overflow-y-auto bg-rail p-4">
    <section class="card m-auto w-full max-w-md wrap-anywhere shadow-frame" aria-labelledby="web-login-title">
        <header class="flex items-center gap-3 border-b border-line px-5 py-4">
            <Icon name="badge" size={24} class="shrink-0 text-muted" />
            <div class="min-w-0">
                <h1 id="web-login-title" class="text-lg font-bold">Mobile Data Terminal</h1>
                {#if info?.name}<p class="text-sm text-muted">{info.name}</p>{/if}
            </div>
        </header>

        <div class="flex flex-col gap-4 p-5">
            {#if !info}
                {#if busy || !error}
                    <p role="status" class="flex items-center gap-2 text-sm text-muted">
                        <Icon name="clock" size={16} /> Connecting…
                    </p>
                {/if}
            {:else if info.characters}
                <h2 class="font-semibold">Choose a character</h2>
                {#if info.characters.length}
                    <div class="flex flex-col gap-3">
                        {#each info.characters as character (character.citizenid)}
                            <button type="button" class="row disabled:opacity-50" disabled={busy}
                                onclick={() => onselect(character.citizenid)}>
                                <Icon name="user" class="shrink-0 text-muted" />
                                <span class="min-w-0 flex-1">
                                    <span class="font-semibold">{character.name}</span>
                                    <span class="sub">{[character.jobLabel, character.gradeLabel].filter(Boolean).join(' · ')}</span>
                                </span>
                            </button>
                        {/each}
                    </div>
                {:else}
                    <p class="text-sm text-muted">No characters are available. Sign out and get a new pairing code in game.</p>
                {/if}
            {:else}
                <div class="flex flex-col gap-1">
                    <h2 class="font-semibold">Staff sign-in</h2>
                    <p id="pair-help" class="text-sm text-muted">
                        Open the MDT in game. Select the arrow beside your name, then <strong class="font-semibold text-text">Browser access</strong> to get a one-time code.
                    </p>
                </div>
                <form method="post" autocomplete="off" data-no-draft class="flex flex-col gap-3" onsubmit={pair}>
                    <Field label="Pairing code">
                        <input type="text" class="h-11 min-w-0 px-3 font-mono text-base tracking-wide"
                            placeholder="12 letters or numbers" autocapitalize="characters" spellcheck="false"
                            autocomplete="off" autocorrect="off" required readonly={busy} aria-invalid={invalid}
                            aria-describedby={invalid ? 'pair-help pair-error' : 'pair-help'}
                            {value} oninput={formatCode} />
                    </Field>
                    {#if invalid}
                        <p id="pair-error" role="alert" class="text-sm text-danger">Use exactly 12 letters or numbers. Spaces and hyphens are optional.</p>
                    {/if}
                    <Button type="submit" size="lg" disabled={busy || !ready}>
                        <Icon name="lock" size={16} /> {busy ? 'Signing in…' : 'Sign in'}
                    </Button>
                </form>
            {/if}

            {#if error}
                <p role="alert" class="flex items-start gap-2 text-sm text-danger">
                    <Icon name="alert" size={18} class="shrink-0" /> {error}
                </p>
            {/if}
        </div>

        {#if info?.characters || (!info && error)}
            <footer class="flex items-center justify-end gap-2 border-t border-line px-5 py-3">
                {#if info?.characters}
                    {#if busy}<span role="status" class="text-sm text-muted">Please wait…</span>{/if}
                    <Button type="button" variant="subtle" disabled={busy} onclick={() => onsignout()}>
                        <Icon name="power" size={16} /> Sign out
                    </Button>
                {:else}
                    <Button type="button" disabled={busy} onclick={() => onretry()}>Try again</Button>
                {/if}
            </footer>
        {/if}
    </section>
</div>
