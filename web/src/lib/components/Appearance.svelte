<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { appearance, defaults, inks, surfaces, saveAppearance } from '../appearance.svelte.js'
    import Modal from './Modal.svelte'
    import Icon from './Icon.svelte'

    let { onclose } = $props()
    const saved = untrack(() => ({ ...appearance }))
    let typed = $state(saved.colour.toUpperCase())
    const valid = $derived(/^#?([0-9a-f]{3}|[0-9a-f]{6})$/i.test(typed.trim()))

    function choose(hex) {
        typed = hex.toUpperCase()
        appearance.colour = hex
    }
    function update(value) {
        typed = value
        if (!valid) return
        const hex = value.trim().replace(/^#/, '').toLowerCase()
        appearance.colour = '#' + (hex.length === 3 ? [...hex].map(v => v + v).join('') : hex)
    }
    function cancel() {
        Object.assign(appearance, saved)
        onclose()
    }
    function apply() {
        if (!valid) return
        saveAppearance()
        onclose()
    }
</script>

<Modal title="Appearance" width={434} onclose={cancel} draftKey={false}>
    <fieldset>
        <legend>Background</legend>
        <div class="choices">
            {#each surfaces as [id, name]}
                <button type="button" aria-pressed={appearance.tone === id} onclick={() => appearance.tone = id}>{name}</button>
            {/each}
        </div>
    </fieldset>
    <fieldset>
        <legend>Accent colour</legend>
        <div class="swatches">
            {#each inks as [hex, label]}
                <button type="button" aria-pressed={appearance.colour === hex} aria-label={label} title={label} style:background={hex} onclick={() => choose(hex)}>
                    {#if appearance.colour === hex}<Icon name="check" size={18} />{/if}
                </button>
            {/each}
            <input type="color" aria-label="Choose custom colour" value={appearance.colour} oninput={event => choose(event.currentTarget.value)} />
        </div>
        <div class="hex">
            <input aria-label="Hex colour" value={typed} maxlength="7" spellcheck="false" aria-invalid={!valid} oninput={e => update(e.currentTarget.value)} />
            <button type="button" onclick={() => { appearance.tone = defaults.tone; choose(defaults.colour) }}>Restore defaults</button>
        </div>
        {#if !valid}<p role="alert" class="text-sm text-danger">Enter 3 or 6 hexadecimal digits.</p>{/if}
    </fieldset>
    {#snippet footer()}
        <Button variant="subtle" onclick={cancel}>Cancel</Button>
        <Button disabled={!valid} onclick={apply}>Save colours</Button>
    {/snippet}
</Modal>

<style>
    legend { font-size:14px; font-weight:600; margin-bottom:10px; }
    .choices, .hex, .swatches { display:flex; gap:9px; align-items:center; flex-wrap:wrap; }
    .choices button, .hex input { font-size:14px; padding:9px; border-radius:var(--radius-sm); border:1px solid var(--border-strong); }
    .choices button { flex:1; }
    .choices button[aria-pressed=true] { color:var(--accent-light); border-color:var(--accent-mark); background:var(--chosen); }
    .swatches { justify-content:space-between; padding:2px; }
    .swatches button, .swatches input { height:34px; width:34px; padding:0; cursor:pointer; }
    .swatches button { display:grid; place-items:center; border-radius:50%; color:var(--action-ink); }
    .swatches button[aria-pressed=true] { box-shadow:0 0 0 2px var(--pop), 0 0 0 3px var(--text); }
    .hex { margin:16px 0 6px; justify-content:space-between; }
    .hex input { width:115px; font-family:var(--font-mono); }
    .hex button { color:var(--accent-light); font-weight:600; font-size:14px; }
    .hex button:hover { text-decoration:underline; }
</style>
