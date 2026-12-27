<script>
    let { value = $bindable(''), label = null, hint = null, placeholder = '', type = 'text', class: className = '' } = $props()
</script>

<label class="field {className}">
    {#if label}<span class="label">{label}</span>{/if}
    <input {type} {placeholder} bind:value />
    {#if hint}<span class="hint">{hint}</span>{/if}
</label>

<style>
    .field {
        display: flex;
        flex-direction: column;
        gap: 6px;
    }

    .label {
        font-size: 12px;
        font-weight: 600;
        color: var(--text-muted);
    }

    .hint {
        font-size: 11.5px;
        color: var(--text-dim);
    }

    input {
        height: 38px;
        padding: 0 12px;
        border: 0;
        border-radius: var(--radius-sm);
        background: rgba(9, 12, 18, 0.6);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--border-strong);
        outline: none;
        caret-color: var(--accent-light);
        transition: box-shadow 140ms var(--ease), background 140ms var(--ease);
    }

    input:focus {
        background: rgba(9, 12, 18, 0.8);
        box-shadow: inset 0 0 0 1px var(--accent), 0 0 0 3px var(--accent-25);
    }

    input::placeholder {
        color: var(--text-dim);
    }
</style>
