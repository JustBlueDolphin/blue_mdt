<script>
    import { services } from '../services.js'

    let { value = '', onchange, placeholder = null, label = 'Service guide', types = null } = $props()
    const groups = [
        ['police', 'Law enforcement'], ['ems', 'Health, fire and rescue'],
        ['doj', 'Justice'], ['lawyer', 'Legal services'], ['civil', 'Public services'],
    ]
</script>

<select aria-label={label} data-no-draft {value} onchange={e => onchange(e.currentTarget.value)}>
    {#if placeholder}<option value="">{placeholder}</option>{/if}
    {#each groups as [type, heading]}
        {#if !types || types.includes(type)}
            <optgroup label={heading}>
                {#each services.filter(p => p.type === type) as profile (profile.short)}
                    <option value={profile.short}>{profile.short} · {profile.name}</option>
                {/each}
            </optgroup>
        {/if}
    {/each}
</select>

<style>
    select { width: 100%; height: 36px; min-width: 0; padding: 0 10px; font-size: 14px; text-overflow: ellipsis; }
</style>
