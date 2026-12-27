<script>
    import { parts } from './common.js'
    let { injuries = $bindable({}), readonly = false } = $props()

    // Front view. Marker, side of the drawing and label centre, in the same 340 × 320 grid.
    const markers = [
        ['HEAD', 170, 24, 0, 21], ['NECK', 170, 49, 1, 24],
        ['UPPER_BODY', 153, 79, 0, 60], ['SPINE', 170, 99, 1, 61],
        ['LOWER_BODY', 170, 134, 0, 96],
        ['RARM', 122, 113, 0, 133], ['LARM', 218, 113, 1, 102],
        ['RHAND', 106, 166, 0, 170], ['LHAND', 234, 166, 1, 148],
        ['RFINGER', 102, 184, 0, 207], ['LFINGER', 238, 184, 1, 188],
        ['RLEG', 150, 229, 0, 247], ['LLEG', 190, 229, 1, 236],
        ['RFOOT', 145, 302, 0, 296], ['LFOOT', 195, 302, 1, 292],
    ]
    const colour = (level) => !level ? 'var(--text-dim)' : level < 3 ? 'var(--tone-amber)' : 'var(--tone-red)'

    function change(key) {
        const level = (injuries[key] ?? 0) + 1
        if (level > 4) delete injuries[key]
        else injuries[key] = level
    }
</script>

<div class="map" role="group" aria-label="Injury locations">
    <svg viewBox="0 0 340 320" aria-hidden="true">
        <g fill="var(--card-hover)" stroke="var(--chosen)" stroke-width="1.5">
            <path d="M154 20C154 0 186 0 186 20L185 31Q171 59 155 31Z" />
            <path d="M161 42L160 51 136 60 139 87 145 113 139 148Q170 164 201 148L195 113 201 87 204 60 180 51 179 42Z" />
            {#each [false, true] as mirrored}
                <g transform={mirrored ? 'translate(340 0) scale(-1 1)' : ''}>
                    <path d="M136 60Q125 63 123 80L114 111 100 155 113 160 131 121 140 90Z" />
                    <path d="M100 156L95 172 98 190 105 191 112 173 114 178 117 174 113 160Z" />
                    <path d="M139 148Q131 162 140 211L139 230Q132 242 142 284L154 284 163 230 169 157Z" />
                    <path d="M142 285L134 300Q130 311 154 306L154 285Z" />
                </g>
            {/each}
        </g>
        {#each markers as [key, x, y, right, top]}
            <g style:color={colour(injuries[key])}>
                <path d={'M' + x + ' ' + y + ' L' + (right ? 247 : 93) + ' ' + top} fill="none" stroke="currentColor" />
                <circle cx={x} cy={y} r={injuries[key] ? 5 : 3} fill="currentColor" />
            </g>
        {/each}
    </svg>
    {#each markers as [key, , , right, top]}
        {@const level = injuries[key]}
        {@const position = 'top: ' + top / 3.2 + '%; left: ' + (right ? 73 : 0) + '%; --tone: ' + colour(level)}
        {@const label = parts[key] + ', severity ' + (level ?? 0) + ' of 4'}
        {#if readonly}
            <span class="marker" class:marked={level} style={position}>
                {parts[key]}{#if level}<b>{level}<span class="sr-only"> of 4</span></b>{/if}
            </span>
        {:else}
            <button type="button" class="marker" class:marked={level} style={position} aria-label={label} onclick={() => change(key)}>
                {parts[key]}{#if level}<b>{level}</b>{/if}
            </button>
        {/if}
    {/each}
</div>

<style>
    .map { position: relative; width: 100%; max-width: 390px; margin-inline: auto; container-type: inline-size; }
    svg { display: block; width: 100%; }
    .marker {
        position: absolute;
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 4px;
        width: 27%;
        height: 9%;
        transform: translateY(-50%);
        border-radius: var(--radius-sm);
        color: var(--text-muted);
        font-size: 13px;
        font-weight: 600;
        line-height: 1.05;
        text-align: center;
    }
    button.marker { background: var(--card-hover); color: var(--text); }
    button.marker:hover { background: var(--chosen); }
    .marker.marked { color: var(--tone); }
    @container (width < 360px) {
        .marker { font-size: 12px; gap: 2px; }
    }
</style>
