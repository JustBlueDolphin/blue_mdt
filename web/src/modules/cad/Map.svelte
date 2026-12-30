<script>
    import { tick } from 'svelte'
    import { quantity } from '$lib/format.js'
    import Icon from '$lib/components/Icon.svelte'
    import image from '../dispatch/map.svg'
    import { ATLAS, fit, mapped, markers } from './board.js'

    let { calls, units, selected, choose, tiles, onTileError } = $props()
    let width = $state(0), height = $state(0), viewport = $state(), picker = $state()
    let zoom = $state(1), cluster = $state(null)
    // Keep the complete schematic underneath until the entire atlas is ready.
    // A missing resource or even one bad tile leaves no gaps in the map.
    let loaded = $state(0)
    const atlas = $derived(tiles.length > 0 && loaded === tiles.length)
    const size = $derived(fit(width, height, ATLAS))
    const bounds = $derived(atlas ? ATLAS : undefined)
    const groups = $derived(markers([...calls, ...units], width, height, bounds))
    const nearby = $derived(groups.find(g => g.items[0].key === cluster)?.items ?? [])

    // Bring the chosen marker into a zoomed viewport on selection only.
    // A routine position update must not undo the user's own scrolling.
    $effect(() => {
        atlas
        if (!selected) return
        tick().then(() => viewport?.querySelector('.chosen')?.scrollIntoView({ block: 'nearest', inline: 'nearest' }))
    })

    async function resize(next) {
        const factor = next / zoom
        const x = (viewport.scrollLeft + viewport.clientWidth / 2) * factor
        const y = (viewport.scrollTop + viewport.clientHeight / 2) * factor
        cluster = null
        zoom = next
        await tick()
        viewport?.scrollTo(x - viewport.clientWidth / 2, y - viewport.clientHeight / 2)
    }

    async function inspect(items) {
        cluster = null
        if (items.length === 1) return choose(items[0])
        cluster = items[0].key
        await tick()
        picker?.querySelector('.location')?.focus()
    }

    function closePicker() {
        viewport?.querySelector('[aria-expanded=true]')?.focus()
        cluster = null
    }
</script>

<section class="card region" aria-label="Dispatch map">
    <header>
        <h2>Map</h2>
        <div class="grow"></div>
        <button aria-label="Zoom out" disabled={zoom === 1} onclick={() => resize(zoom - 1)}>−</button>
        <button aria-label="Reset map zoom" disabled={zoom === 1} onclick={() => resize(1)}>{zoom}×</button>
        <button aria-label="Zoom in" disabled={zoom === 4} onclick={() => resize(zoom + 1)}>+</button>
    </header>
    <div class="viewport" bind:this={viewport}>
        <div class="canvas" style:width={zoom * 100 + '%'} style:height={zoom * 100 + '%'} bind:clientWidth={width} bind:clientHeight={height}>
            {#if !atlas}<img class="schematic" src={image} alt="San Andreas overview" draggable="false" />{/if}
            {#if tiles.length}
                <div class="atlas" class:ready={atlas} style:width={size.width + 'px'} style:height={size.height + 'px'}
                    role="img" aria-label="San Andreas dispatch map" aria-hidden={!atlas}>
                    {#each tiles as src (src)}
                        <img {src} alt="" draggable="false" onload={() => loaded++} onerror={onTileError} />
                    {/each}
                </div>
            {/if}
            {#each groups as group (group.items[0].key)}
                {@const first = group.items[0]}
                {@const total = group.items.length}
                {@const label = total === 1 ? first.label : total + ' nearby calls and units, including ' + first.label}
                <button class="marker" class:unit={!first.priority} class:urgent={first.priority === 1}
                    class:chosen={group.items.some(it => it.key === selected)}
                    style:left={group.x + 'px'} style:top={group.y + 'px'}
                    aria-expanded={total > 1 ? cluster === first.key : undefined}
                    aria-label={label} title={label} onclick={() => inspect(group.items)}>
                    {#if total > 1}×{total}
                    {:else if first.priority}P{first.priority}
                    {:else}<Icon name="user" size={16} />{/if}
                </button>
            {/each}
        </div>
    </div>
    {#if nearby.length > 1}
        <div class="picker" bind:this={picker}>
            <div class="flex items-center justify-between gap-2 px-2 py-1">
                <strong>At this location</strong>
                <button class="step" aria-label="Close nearby list" onclick={closePicker}><Icon name="x" size={16} /></button>
            </div>
            {#each nearby as item (item.key)}
                <button class="location" onclick={() => { cluster = null; choose(item) }}>
                    <Icon name={item.priority ? 'radio' : 'user'} size={16} class="shrink-0" />
                    {item.label}
                </button>
            {/each}
        </div>
    {/if}
    <footer>
        <span><Icon name="radio" size={15} /> {quantity(calls.filter(row => mapped(row, bounds)).length, 'call')}</span>
        <span><Icon name="user" size={15} /> {quantity(units.filter(row => mapped(row, bounds)).length, 'unit')}</span>
        {#if atlas}<span title="GTA V Map Atlas tiles from blue_dispatch">Map GPLv3</span>{/if}
    </footer>
</section>

<style>
    .region { position: relative; min-height: 0; overflow: hidden }
    header, footer, footer span { display: flex; align-items: center; gap: 6px }
    header { padding: 4px 10px 4px 14px }
    header button { width: 30px; height: 30px; border-radius: var(--radius-sm); color: var(--text); font-weight: 600 }
    header button:disabled { opacity: .55 }
    header button:enabled:hover, .location:hover { background: var(--chosen) }
    .viewport { flex: 1; min-height: 0; overflow: auto; background: #111b21 }
    .canvas { position: relative }
    .schematic { width: 100%; height: 100%; object-fit: contain }
    .atlas {
        position: absolute; inset: 0; margin: auto; pointer-events: none; overflow: hidden; opacity: 0;
        display: grid; grid-template: repeat(4, 25%) / repeat(4, 25%);
    }
    .atlas.ready { opacity: .65 }
    .atlas img { width: calc(100% + 1px); height: calc(100% + 1px); max-width: none }
    .marker {
        position: absolute; transform: translate(-50%, -50%); width: 34px; height: 28px;
        display: grid; place-items: center; border-radius: 5px; background: #ffd087; color: #111b21;
        box-shadow: 0 0 0 2px #111b21; font-size: 13px; font-weight: 700;
    }
    .marker.urgent { background: #ff928c }
    .marker.unit { width: 30px; height: 30px; border-radius: 50%; background: #99d4ff }
    .marker:hover, .marker.chosen { box-shadow: 0 0 0 2px #111b21, 0 0 0 4px white }
    .picker { position: absolute; inset: auto 8px 44px; max-height: 55%; overflow: auto; background: var(--pop); border-radius: var(--radius); box-shadow: var(--frame-sm); font-size: 14px }
    .location { width: 100%; display: flex; gap: 8px; padding: 8px; align-items: center; text-align: left; overflow-wrap: anywhere; border-top: 1px solid var(--line) }
    footer { flex-wrap: wrap; justify-content: center; gap: 6px 18px; padding: 8px; font-size: 13px; color: var(--text-muted) }
</style>
