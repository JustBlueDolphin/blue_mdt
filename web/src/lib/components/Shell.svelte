<script>
    // The tablet: the bar on top, the tabs, the open pages, the menu and the rail of tools at the right.
    import { tick } from 'svelte'
    import { getPage, navSections } from '../registry.js'
    import { activate, close, cycle, dock, moveTab, navigate, open, pin, reading, router, tabRange } from '../router.svelte.js'
    import { dragTab } from '../tabDrag.js'
    import { session } from '../session.svelte.js'
    import { ui } from '../ui.svelte.js'
    import { newAction, startNew } from '../actions.js'
    import { status } from '../format.js'
    import AccessEditor from './AccessEditor.svelte'
    import { website } from '../browser.js'
    import WebAccess from './WebAccess.svelte'
    import QuickStatus from './QuickStatus.svelte'
    import Shortcuts from './Shortcuts.svelte'
    import DraftNotice from './DraftNotice.svelte'
    import LazyPage from './LazyPage.svelte'
    import ConfirmDialog from './ConfirmDialog.svelte'
    import Icon from './Icon.svelte'
    import Notifications from './Notifications.svelte'
    import Palette from './Palette.svelte'
    import Revisions from './Revisions.svelte'

    let { onexit } = $props()

    const sections = $derived(navSections())
    const primary = $derived(session.departments.find((d) => d.id === session.me?.primary))
    const current = $derived(router.tabs.find((t) => t.key === router.active))
    const activePage = $derived(current?.page)
    const staff = $derived(session.mode === 'mdt')
    let windowWidth = $state(window.innerWidth)
    const narrow = $derived(website ? windowWidth < 940 : staff && router.dock)
    const record = $derived(staff ? current?.tools : null)

    const sectionIcons = { Records: 'folder', People: 'users', Department: 'badge' }
    let menu = $state(false)
    let expanded = $state(null)
    let menuRoot, menuButton
    let dropdown = $state()
    let help = $state(false)
    let quick = $state(false)
    let pairing = $state(false)
    let tool = $state(null)

    let strip = $state()
    let stripWidth = $state(0)
    let overflowing = $state(false)
    let drag = $state.raw(null)
    let cancelDrag, suppressClick = false

    function grab(event, tab, index) {
        if (event.button !== 0 || !event.isPrimary || cancelDrag || ui.dialogs) return
        suppressClick = false
        const range = tabRange(tab)
        if (range[0] === range[1]) return
        cancelDrag = dragTab(event, strip, index, range, preview => drag = preview, (to, moved) => {
            cancelDrag = null
            drag = null
            suppressClick = moved
            if (to != null) moveTab(tab.key, to)
        })
    }

    // A resize or a changed set of tabs invalidates the measurements taken at pointer down.
    $effect(() => {
        stripWidth
        session.generation
        ui.dialogs
        for (const tab of router.tabs) tab.pinned
        return () => cancelDrag?.()
    })

    $effect(() => {
        router.tabs.length
        stripWidth
        overflowing = !!strip && strip.scrollWidth > strip.clientWidth + 1
    })

    $effect(() => {
        router.active
        current?.pinned
        stripWidth
        strip?.querySelector('.tab.on')?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
    })

    function scrollTabs(event) {
        if (cancelDrag || !overflowing || event.ctrlKey || event.shiftKey || event.deltaX || !event.deltaY) return
        strip.scrollLeft += event.deltaY * (event.deltaMode === 1 ? 16 : 1)
    }

    const SIZES = ['Small', 'Normal', 'Large']
    const nextSize = $derived(SIZES[(SIZES.indexOf(router.reading) + 1) % SIZES.length])

    $effect(() => {
        router.active
        menu = false
        tool = null
    })

    function dismissMenu() {
        menu = false
        menuButton.focus({ preventScroll: true })
    }

    function outsideMenu(event) {
        if (menu && !event.composedPath().includes(menuRoot)) menu = false
    }

    async function toggleMenu(keyboard) {
        if (menu) return dismissMenu()
        expanded = getPage(activePage)?.nav?.section ?? null
        menu = true
        if (keyboard) {
            await tick()
            const target = dropdown?.querySelector('[aria-current="page"]') ?? dropdown?.querySelector('button')
            target?.focus()
        }
    }

    function go(page) {
        dismissMenu()
        open(page)
    }

    function moveInMenu(event) {
        if (!menu || !dropdown || event.altKey || event.ctrlKey || event.metaKey) return false
        const buttons = [...dropdown.querySelectorAll('button')]
        if (!buttons.length) return false
        const index = buttons.indexOf(event.target)
        const last = buttons.length - 1
        const branch = event.target.closest?.('.branch')
        const heading = branch?.querySelector('[aria-expanded]')
        switch (event.key) {
            case 'ArrowDown': buttons[index === last ? 0 : index + 1].focus(); break
            case 'ArrowUp': buttons[index <= 0 ? last : index - 1].focus(); break
            case 'Home': buttons[0].focus(); break
            case 'End': buttons[last].focus(); break
            case 'ArrowRight':
                if (heading !== event.target) return false
                if (heading.getAttribute('aria-expanded') === 'false') heading.click()
                else buttons[index + 1]?.focus()
                break
            case 'ArrowLeft':
                if (!heading) return false
                heading.focus()
                expanded = null
                break
            default: return false
        }
        event.preventDefault()
        return true
    }

    // CEF may also send the browser key for a mouse button. Consume the native
    // navigation events, but only follow one visit per press.
    let lastSide
    function mouseHistory(event) {
        const { button, type, timeStamp } = event
        if (button !== 3 && button !== 4) return
        const duplicate = lastSide?.button === button && type !== 'mousedown' &&
            (lastSide.type === 'mousedown' || type === 'auxclick' && lastSide.type === 'mouseup' && timeStamp - lastSide.timeStamp < 100)
        lastSide = { button, type, timeStamp }
        if (!duplicate && !event.defaultPrevented && !ui.dialogs && !cancelDrag) navigate(button === 3 ? -1 : 1)
        event.preventDefault()
    }

    function onkeydown(event) {
        if (event.defaultPrevented || event.isComposing) return
        const ctrl = event.ctrlKey || event.metaKey
        const key = event.key.toLowerCase()
        const editing = event.target?.closest?.('input, textarea, select, [contenteditable], [role="textbox"]')
        const browser = key === 'browserback' || key === 'browserforward'
        if (browser || (!editing && !ctrl && !event.shiftKey && event.altKey && (key === 'arrowleft' || key === 'arrowright'))) {
            event.preventDefault()
            const back = key === 'browserback' || key === 'arrowleft'
            if (browser && lastSide?.button === (back ? 3 : 4) && event.timeStamp - lastSide.timeStamp < 100) return
            if (!editing && !event.repeat && !ui.dialogs && !cancelDrag) navigate(back ? -1 : 1)
            return
        }
        if (ui.dialogs) return
        if (cancelDrag) {
            if (key === 'escape') {
                event.preventDefault()
                cancelDrag()
            }
            return
        }
        if (key === 'escape') {
            event.preventDefault()
            if (event.repeat) return
            if (menu) dismissMenu()
            else if (!website) onexit()
            return
        }
        if (moveInMenu(event)) return
        if (editing) return
        if (ctrl && key === 'k' && staff) ui.palette = true
        else if (ctrl && key === 'w') close()
        else if (ctrl && key === 'tab') cycle(event.shiftKey ? -1 : 1)
        else if (event.altKey && key === 'p' && staff) pin()
        else if (event.altKey && key === 's' && staff) quick = true
        else if (ctrl || event.altKey || event.repeat) return
        else if (key === '?') help = true
        else if (key === 'm') toggleMenu(true)
        else if (key === 'n' && newAction(activePage)) startNew(newAction(activePage))
        else if (key === '/' || key === 'f6') {
            const page = document.querySelector('[data-mdt-page]:not(.hidden)')
            const selector = key === '/' ? '.search input' : 'button:not(:disabled), input, select, textarea, [tabindex="0"]'
            page?.querySelector(selector)?.focus()
        } else return
        event.preventDefault()
    }
</script>

<svelte:window bind:innerWidth={windowWidth} {onkeydown} onpointerdown={outsideMenu} onfocusin={outsideMenu}
    onmousedown={mouseHistory} onmouseup={mouseHistory} onauxclick={mouseHistory} />

{#snippet destination(page)}
    <button class:on={activePage === page.id} aria-current={activePage === page.id ? 'page' : undefined} onclick={() => go(page.id)}>
        <Icon name={page.icon} size={18} />{page.title}
    </button>
{/snippet}

<div class="fixed inset-0 grid grid-cols-1 grid-rows-1 place-items-center">
    <div class="tablet" class:narrow class:website>
        <header class="bar">
            <div class="flex-none" bind:this={menuRoot}>
                <button class="menu-button" class:on={menu} aria-label="Menu" title="All pages (M)" aria-expanded={menu}
                    bind:this={menuButton} onclick={(event) => toggleMenu(event.detail === 0)}>
                    <Icon name={menu ? 'x' : 'menu'} size={24} stroke={2.2} />
                </button>
                {#if menu}
                    <nav class="menu bg-window p-2" aria-label="All pages" bind:this={dropdown}>
                        {#each sections as group (group.section)}
                            {#if group.pages.length === 1}
                                {@render destination(group.pages[0])}
                            {:else}
                                {@const shown = expanded === group.section}
                                <div class="branch">
                                    <button aria-expanded={shown} onclick={() => (expanded = shown ? null : group.section)}>
                                        <Icon name={sectionIcons[group.section] ?? group.pages[0].icon} size={18} />
                                        {group.section}
                                        <Icon name={shown ? 'down' : 'right'} size={16} class="ml-auto" />
                                    </button>
                                    {#if shown}
                                        <div class="children">
                                            {#each group.pages as page (page.id)}
                                                {@render destination(page)}
                                            {/each}
                                        </div>
                                    {/if}
                                </div>
                            {/if}
                        {:else}
                            <p class="p-3 text-sm text-muted">No pages are available to you.</p>
                        {/each}
                    </nav>
                {/if}
            </div>
            {#if staff}
                <button class="find" aria-label="Search" title="Search (Ctrl+K)" onclick={() => (ui.palette = true)}>
                    <span>Search everything…</span><Icon name="search" size={17} />
                </button>
                <button class="who" aria-label="Quick status and callsign" title="My status and callsign (Alt+S)" onclick={() => (quick = true)}>
                    <span class="name"><i style="background: var(--tone-{status(session.me?.status).tone})"></i>{session.me?.name}</span>
                    <span class="rank">{session.me?.rank ?? primary?.short ?? 'Off duty'}{session.me?.callsign ? ` (${session.me.callsign})` : ''}</span>
                </button>
            {:else}
                <div class="who">
                    <span class="name">San Andreas</span>
                    <span class="rank">Public records</span>
                </div>
            {/if}
            <span class="crest" title={primary?.name ?? 'San Andreas'}>
                {#if primary?.logo}<img src={primary.logo} alt="" />
                {:else}<span style="background: {primary?.colour ?? 'var(--accent)'}"><Icon name="shield" size={24} /></span>{/if}
            </span>
        </header>

        <div class="tab-strip">
            {#if overflowing}
                <button class="small" aria-label="Previous tab" title="Previous tab (Ctrl+Shift+Tab)" onclick={() => cycle(-1)}><Icon name="left" size={16} /></button>
            {/if}
            <div class="tabs" bind:this={strip} bind:clientWidth={stripWidth} onwheel={scrollTabs} class:dragging={!!drag}
                style:--slot-left={drag && `${drag.left}px`} style:--slot-width={drag && `${drag.width}px`}>
                {#each router.tabs as tab, i (tab.key)}
                    {@const page = getPage(tab.page)}
                    <div class="tab" class:on={tab.key === router.active} class:held={drag?.from === i}
                        class:left={drag && drag.from < i && i <= drag.to} class:right={drag && drag.from > i && i >= drag.to}
                        style:transform={drag?.from === i ? `translateX(${drag.offset}px)` : null}>
                        <button class="open" title={tab.sub ? `${tab.title}\n${tab.sub}` : tab.title}
                            onpointerdown={event => grab(event, tab, i)}
                            onclick={event => { if (!suppressClick || !event.detail) activate(tab.key) }}>
                            <Icon name={page?.icon ?? 'lock'} size={16} />
                            <span class="words">
                                <span class="title">{page ? tab.title : 'No access'}</span>
                                {#if page && tab.sub}<span class="sub">{tab.sub}</span>{/if}
                            </span>
                        </button>
                        {#if staff && (tab.pinned || tab.key === router.active)}
                            <button class="small" class:pinned={tab.pinned} aria-label={tab.pinned ? 'Unpin tab' : 'Pin tab'} title={tab.pinned ? 'Unpin tab' : 'Pin tab'} onclick={() => pin(tab.key)}><Icon name="pin" size={13} /></button>
                        {/if}
                        {#if !tab.pinned}<button class="small shut" aria-label="Close tab" title="Close tab" onclick={() => close(tab.key)}><Icon name="x" size={13} /></button>{/if}
                    </div>
                {/each}
            </div>
            {#if overflowing}
                <button class="small" aria-label="Next tab" title="Next tab (Ctrl+Tab)" onclick={() => cycle(1)}><Icon name="right" size={16} /></button>
            {/if}
        </div>

        <div class="body">
            <div class="relative min-h-0 min-w-0 flex-1">
                {#each [...router.tabs, ...router.lists] as tab (tab.key)}
                    {@const page = getPage(tab.page)}
                    <div data-mdt-page={tab.page} class="absolute inset-0 flex flex-col overflow-hidden" class:hidden={tab.key !== router.active}>
                        {#if page}
                            <DraftNotice scope={tab.key} />
                            <LazyPage load={page.load} params={tab.params} {tab} />
                        {:else}
                            <p class="p-6 text-sm text-dim">This page is not available.</p>
                        {/if}
                    </div>
                {/each}
            </div>

            <aside class="rail">
                {#if staff}<Notifications />{/if}
                {#if record}
                    {#if record.history}<button class="top-button" aria-label="History" title="History: who changed what" onclick={() => (tool = 'history')}><Icon name="history" size={20} /></button>{/if}
                    {#if record.access}<button class="top-button" aria-label="Access" title="Access: who can see this" onclick={() => (tool = 'access')}><Icon name="eye" size={20} /></button>{/if}
                {/if}
                <span class="flex-1"></span>
                {#if staff}
                    <button class="top-button" aria-label="Text size: {router.reading}" title="Text size: {router.reading}. Click for {nextSize.toLowerCase()}." onclick={() => reading(nextSize)}><Icon name="text" size={20} /></button>
                    {#if !website}<button class="top-button" aria-label={narrow ? 'Full view' : 'Dock right'} title={narrow ? 'Full view' : 'Dock right'} aria-pressed={narrow} onclick={dock}><Icon name="dock" size={20} /></button>{/if}
                    {#if session.browser && !website}
                        <button class="top-button" aria-label="Browser access" title="Browser access" onclick={() => (pairing = true)}>
                            <Icon name="link" size={20} />
                        </button>
                    {/if}
                {/if}
                <button class="top-button" aria-label="Shortcuts" title="Shortcuts (?)" onclick={() => (help = true)}><Icon name="help" size={20} /></button>
                <button class="top-button" aria-label={website ? 'Sign out' : 'Close MDT'} title={website ? 'Sign out' : 'Close (Esc)'} onclick={onexit}><Icon name="power" size={20} /></button>
            </aside>
        </div>
        <!-- Inside the tablet, so a docked MDT never covers the road with a dialog. -->
        {#if ui.palette && staff}<Palette />{/if}
        {#if help}<Shortcuts page={activePage} onclose={() => (help = false)} />{/if}
        {#if pairing && session.browser && !website}<WebAccess onclose={() => (pairing = false)} />{/if}
        {#if quick && staff}<QuickStatus onclose={() => (quick = false)} />{/if}
        {#if record && tool === 'access'}<AccessEditor type={record.type} id={record.id} onclose={() => (tool = null)} />{/if}
        {#if record && tool === 'history'}<Revisions type={record.type} id={record.id} onclose={() => (tool = null)} />{/if}
        <ConfirmDialog />
    </div>
</div>

<style>
    /* Drawn for 1600 x 900 and scaled to the screen, so it reads the same at 1080p and 4K. `contain` keeps the
       dialogs inside. */
    .tablet {
        display: flex;
        flex-direction: column;
        contain: layout paint;
        width: 98.4%;
        height: 97.4%;
        zoom: var(--scale);
        border-radius: 8px;
        background: var(--page);
        color: var(--text);
        color-scheme: dark; /* for the browser's own lists and calendars; never on the page itself, that greys out the game */
        animation: rise 0.18s var(--ease);
    }

    .tablet.website {
        width: 100%;
        height: 100%;
        border-radius: 0;
    }

    .tablet.narrow:not(.website) {
        justify-self: end;
        margin-right: 0.8%;
        width: max(36%, 520px);
    }

    @keyframes rise {
        from {
            opacity: 0;
            transform: translateY(14px);
        }
    }

    .bar {
        --bar-height: 70px;
        --bar-start: 14px;
        display: flex;
        flex: none;
        align-items: center;
        gap: 12px;
        height: var(--bar-height);
        padding: 4px 18px 0 var(--bar-start);
    }

    .menu-button {
        display: grid;
        flex: none;
        place-items: center;
        width: 42px;
        height: 42px;
        border-radius: var(--radius-sm);
        color: var(--text);
    }

    .menu-button:hover,
    .menu-button.on {
        background: var(--card-hover);
    }

    .find {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 10px;
        width: 330px;
        height: 42px;
        padding: 0 14px;
        border-radius: var(--radius-sm);
        background: var(--card);
        box-shadow: inset 0 0 0 1px var(--line);
        color: var(--text-muted);
        font-size: 14px;
    }

    .find:hover {
        background: var(--card-hover);
        color: var(--text);
    }

    .who {
        display: flex;
        min-width: 0;
        flex-direction: column;
        align-items: flex-end;
        justify-content: center;
        gap: 2px;
        margin-left: auto;
        height: 56px;
        padding: 0 10px;
        border-radius: var(--radius-sm);
        line-height: 1.25;
        white-space: nowrap;
    }

    button.who:hover {
        background: var(--card);
    }

    .name {
        display: flex;
        align-items: center;
        gap: 9px;
        font-size: 17px;
        font-weight: 700;
    }

    .name i {
        width: 9px;
        height: 9px;
        border-radius: 50%;
    }

    .rank {
        font-size: 13px;
        color: var(--text-muted);
    }

    .crest {
        display: grid;
        flex: none;
        place-items: center;
        height: 52px;
    }

    .crest img {
        width: 50px;
        height: 50px;
        object-fit: contain;
    }

    .crest > span {
        display: grid;
        place-items: center;
        width: 44px;
        height: 44px;
        border-radius: var(--radius-sm);
        color: var(--color-white);
    }

    .tab-strip {
        display: flex;
        flex: none;
        align-items: center;
        padding: 2px 14px 0;
        box-shadow: inset 0 -1px var(--line);
    }

    .tabs {
        --gap: 4px;
        position: relative;
        display: flex;
        min-width: 0;
        flex: 1;
        gap: var(--gap);
        overflow-x: auto;
        padding: 0 6px;
        scrollbar-width: none;
    }

    .tab {
        display: flex;
        flex: 0 1 262px;
        min-width: 148px;
        align-items: center;
        height: 48px;
        padding-right: 5px;
        border-radius: var(--radius-sm) var(--radius-sm) 0 0;
        color: var(--text-dim);
    }

    .tab:hover:not(.on, .held) {
        background: var(--well-hover);
        color: var(--text-muted);
    }

    .tab.on {
        background: var(--card);
        box-shadow: inset 0 -2px var(--tone-blue);
        color: var(--text);
    }

    .tabs.dragging::before {
        content: '';
        position: absolute;
        top: 0;
        left: var(--slot-left);
        z-index: 2;
        width: var(--slot-width);
        height: 100%;
        border-radius: var(--radius-sm) var(--radius-sm) 0 0;
        box-shadow: inset 0 0 0 1px var(--accent-25), inset 0 -3px var(--accent-light);
        pointer-events: none;
    }

    @media (prefers-reduced-motion: no-preference) {
        .dragging .tab:not(.held) {
            transition: transform 135ms var(--ease);
        }
    }

    .tab.left { transform: translateX(calc(-100% - var(--gap))); }
    .tab.right { transform: translateX(calc(100% + var(--gap))); }

    .dragging .tab.held {
        z-index: 1;
        background: var(--chosen);
        color: var(--text);
        box-shadow: var(--frame-sm);
    }

    .tab.held .title,
    .tab.held .sub {
        color: var(--text);
    }

    .dragging .open { cursor: grabbing; }

    .open {
        touch-action: none;
        user-select: none;
        cursor: grab;
        display: flex;
        min-width: 0;
        flex: 1;
        align-items: center;
        gap: 10px;
        height: 100%;
        padding-left: 13px;
        text-align: left;
    }

    .open :global(svg) {
        flex: none;
    }

    .words {
        display: flex;
        min-width: 0;
        flex-direction: column;
        line-height: 1.3;
    }

    .words > span {
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
    }

    .title {
        font-size: 14px;
        font-weight: 600;
    }

    .tab:not(.on, .held) .title {
        color: var(--text-muted);
    }

    .sub {
        display: block;
        font-size: 12px;
        color: var(--text-dim);
    }

    .small {
        display: grid;
        flex: none;
        place-items: center;
        width: 24px;
        height: 26px;
        border-radius: var(--radius-sm);
        color: var(--text-dim);
    }

    .small:hover {
        background: var(--card-hover);
        color: var(--text);
    }

    .small.pinned {
        color: var(--accent-light);
    }

    .tab:not(:hover, .on, :focus-within) .shut {
        opacity: 0;
    }

    .body {
        display: flex;
        min-height: 0;
        flex: 1;
    }

    .rail {
        display: flex;
        flex: none;
        flex-direction: column;
        align-items: center;
        gap: 6px;
        width: 56px;
        padding: 18px 0 14px;
    }

    /* The tablet contains this panel, so it stays within the frame at any zoom or dock size. */
    .menu {
        position: absolute;
        top: var(--bar-height);
        left: var(--bar-start);
        z-index: 35;
        width: min(280px, calc(100% - 2 * var(--bar-start)));
        max-height: calc(100% - var(--bar-height) - 12px);
        overflow-y: auto;
        overscroll-behavior: contain;
        border: 1px solid var(--border-strong);
        border-radius: var(--radius);
    }

    .menu button {
        display: flex;
        align-items: center;
        gap: 12px;
        width: 100%;
        min-height: 42px;
        padding: 0 12px;
        border-radius: var(--radius-sm);
        color: var(--text);
        text-align: left;
        font-size: 15px;
        font-weight: 600;
    }

    .menu button :global(svg) {
        flex: none;
        color: var(--text-muted);
    }

    .menu button:hover,
    .menu button[aria-expanded='true'] {
        background: var(--card);
    }

    .menu button.on {
        background: var(--chosen);
    }

    .menu button.on :global(svg) {
        color: var(--text);
    }

    .children {
        margin: 4px 0 4px 20px;
        padding-left: 8px;
        border-left: 1px solid var(--border-strong);
    }

    .children button {
        min-height: 38px;
        font-size: 14px;
    }

    .narrow .bar {
        --bar-height: 62px;
        --bar-start: 10px;
        gap: 8px;
        padding: 0 var(--bar-start);
    }

    .narrow .find {
        min-width: 0;
        width: auto;
        flex: 1;
    }

    .website.narrow .find span {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
    }

    @media (max-width: 560px) {
        .website .find { width: 42px; flex: none; justify-content: center; }
        .website .find span { display: none; }
        .website .who { max-width: calc(100% - 110px); }
    }

    .narrow .crest {
        display: none;
    }

    .narrow .rail {
        width: 44px;
    }
</style>
