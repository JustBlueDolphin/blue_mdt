<script>
    // One header owns navigation, search and tools. Pages keep their own tab state.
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
    import { appearance, paint } from '../appearance.svelte.js'
    import Appearance from './Appearance.svelte'
    import WebAccess from './WebAccess.svelte'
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
    const narrow = $derived(windowWidth < 880 || staff && router.dock)
    let toolsOpen = $state(false)
    let toolButton, toolMenu = $state()
    let searchHost = $state(), searchButton = $state()
    let customising = $state(false)
    $effect(() => {
        session.generation
        paint(appearance.tone, appearance.colour)
    })
    const icons = {dashboard:'home', 'people-warrants':'gavel', 'permissions':'lock'}
    async function toggleTools(last = false) {
        if (toolsOpen) {
            toolsOpen = false
            toolButton?.focus({ preventScroll: true })
            return
        }
        menu = ui.palette = false
        toolsOpen = true
        await tick()
        const controls = toolMenu?.querySelectorAll('button:enabled, select:enabled')
        controls?.[last ? controls.length - 1 : 0]?.focus()
    }

    function moveInTools(event) {
        if (event.altKey || event.ctrlKey || event.metaKey || event.target?.matches?.('select')) return false
        const key = event.key
        if (event.target === toolButton && !toolsOpen && (key === 'ArrowDown' || key === 'ArrowUp')) {
            event.preventDefault()
            toggleTools(key === 'ArrowUp')
            return true
        }
        if (!toolsOpen || !toolMenu || !['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(key)) return false
        const controls = [...toolMenu.querySelectorAll('button:enabled, select:enabled')]
        const index = controls.indexOf(event.target)
        if (index < 0) return false
        const next = key === 'Home' ? 0 : key === 'End' ? controls.length - 1
            : (index + (key === 'ArrowDown' ? 1 : -1) + controls.length) % controls.length
        event.preventDefault()
        controls[next].focus()
        return true
    }

    function chooseTool(action) {
        toolsOpen = false
        toolButton?.focus({ preventScroll: true })
        action()
    }
    const record = $derived(staff ? current?.tools : null)

    const sectionIcons = { Records: 'folder', People: 'users', Department: 'badge' }
    let menu = $state(false)
    let expanded = $state(null)
    let menuRoot, menuButton
    let dropdown = $state()
    let help = $state(false)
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
        if (windowWidth <= 570 && event.pointerType === 'touch') return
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
        strip?.querySelector('.tab.on')?.scrollIntoView({ block: 'nearest', inline: windowWidth<570?'center':'nearest' })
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
        ui.palette = false
        toolsOpen = false
    })

    function dismissMenu() {
        menu = false
        menuButton.focus({ preventScroll: true })
    }

    async function dismissSearch() {
        ui.palette = false
        await tick()
        if (!ui.dialogs && document.activeElement === document.body) searchButton?.focus({ preventScroll: true })
    }

    function search() {
        menu = toolsOpen = false
        ui.palette = true
        searchHost?.querySelector('input')?.focus()
    }

    function outsideMenu(event) {
        if (ui.palette && !event.composedPath().includes(searchHost)) ui.palette = false
        if (menu && !event.composedPath().includes(menuRoot)) menu = false
        if (toolsOpen && !toolMenu?.contains(event.target) && !toolButton?.contains(event.target)) toolsOpen=false
    }

    async function toggleMenu(keyboard) {
        if (menu) return dismissMenu()
        ui.palette = toolsOpen = false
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
            if (ui.palette) dismissSearch()
            else if (toolsOpen) { toolsOpen = false; toolButton?.focus() }
            else if (menu) dismissMenu()
            else if (!website) onexit()
            return
        }
        if (moveInMenu(event) || moveInTools(event)) return
        if (ctrl && key === 'k' && staff) search()
        else if (editing || ui.palette) return
        else if (ctrl && key === 'w') close()
        else if (ctrl && key === 'tab') cycle(event.shiftKey ? -1 : 1)
        else if (event.altKey && key === 'p' && staff) pin()
        else if (ctrl || event.altKey || event.repeat) return
        else if (key === '?') help = true
        else if (key === 'm') toggleMenu(true)
        else if (key === 'n' && newAction(activePage)) startNew(newAction(activePage))
        else if (key === '/' || key === 'f6') {
            const page = document.querySelector('[data-mdt-page]:not(.hidden)')
            const selector = key === '/' ? '.search input,.dir-input' : 'button:not(:disabled), input, select, textarea, [tabindex="0"]'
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
    <div class="tablet watch" class:narrow class:website class:docked={staff && router.dock && windowWidth >= 880}>

        <div class="desk-frame">
            <header class="bar">
                {#if !narrow}
                    <div class="mast-name" title={primary?.name ?? 'Public Safety'}>
                        {#if primary?.logo}
                            <img src={primary.logo} alt="" />
                        {:else}
                            <Icon name="signal" size={29} />
                        {/if}
                        <span>Public Safety</span>
                    </div>
                {/if}
                <div class="menu-host" bind:this={menuRoot}>
                    <button class="menu-button" class:on={menu} aria-label="Menu" title="All pages (M)" aria-expanded={menu}
                        bind:this={menuButton} onclick={(event) => toggleMenu(event.detail === 0)}>
                        <Icon name={menu ? 'x' : 'menu'} size={22} stroke={2} />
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
                    <div class="find-host" bind:this={searchHost}>
                        {#if ui.palette}
                            <Palette onclose={dismissSearch} />
                        {:else}
                            <button type="button" class="find" aria-label="Search" title="Search (Ctrl+K)" bind:this={searchButton} onclick={search}>
                                <Icon name="search" size={19} /><span>Search everything…</span><kbd>Ctrl K</kbd>
                            </button>
                        {/if}
                    </div>
                    <div class="alert-zone"><Notifications /></div>
                    <button type="button" class="who" aria-label="My profile" title={session.me?.name} disabled={!getPage('officer')} onclick={() => open('officer')}>
                        <span class="name"><i data-radio={session.me?.status} style="background:var(--led,var(--tone-{status(session.me?.status).tone}))"></i><span class="truncate">{session.me?.name}</span></span>
                        <span class="rank">{session.me?.callsign || session.me?.rank || primary?.short || 'Off duty'}</span>
                    </button>
                {:else}
                    <div class="who public-name">
                        <span class="name">San Andreas</span>
                        <span class="rank">Public records</span>
                    </div>
                {/if}
                <button class="tools-trigger" aria-label="MDT tools" aria-expanded={toolsOpen} title="MDT tools" bind:this={toolButton} onclick={() => toggleTools()}>
                    <Icon name="down" size={18}/>
                </button>
                {#if toolsOpen}
                    <aside class="tools-popup" bind:this={toolMenu}>
                        {#if record}
                            {#if record.history}<button onclick={()=>chooseTool(()=>tool='history')}><Icon name="history"/>History</button>{/if}
                            {#if record.access}<button onclick={()=>chooseTool(()=>tool='access')}><Icon name="eye"/>Access</button>{/if}
                        {/if}
                        {#if staff}
                            {#if windowWidth <= 570 && getPage('officer')}<button onclick={() => chooseTool(() => open('officer'))}><Icon name="user"/>My profile</button>{/if}
                            <button title={'Click for ' + nextSize.toLowerCase()} onclick={()=>chooseTool(()=>reading(nextSize))}><Icon name="text"/>Text size <span>{router.reading}</span></button>
                            {#if !website && windowWidth >= 880}<button onclick={()=>chooseTool(dock)}><Icon name="dock"/>{narrow?'Full view':'Dock right'}</button>{/if}
                            {#if session.browser && !website}<button onclick={()=>chooseTool(()=>pairing=true)}><Icon name="link"/>Browser access</button>{/if}
                        {/if}
                        <button onclick={() => chooseTool(() => customising = true)}><Icon name="palette" />Appearance</button>
                        <button onclick={()=>chooseTool(()=>help=true)}><Icon name="help"/>Shortcuts</button>
                        <button onclick={()=>chooseTool(onexit)}><Icon name="power"/>{website?'Sign out':'Close MDT'}</button>
                    </aside>
                {/if}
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

                                <Icon name={icons[page?.id] ?? page?.icon ?? 'lock'} size={17} stroke={1.8} />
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

            </div>
        </div>
        <!-- Inside the tablet, so a docked MDT never covers the road with a dialog. -->
        {#if customising}<Appearance onclose={() => (customising = false)} />{/if}
        {#if help}<Shortcuts page={activePage} onclose={() => (help = false)} />{/if}
        {#if pairing && session.browser && !website}<WebAccess onclose={() => (pairing = false)} />{/if}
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
        flex: none;
        width: 9px;
        height: 9px;
        border-radius: 50%;
    }

    .rank {
        font-size: 13px;
        color: var(--text-muted);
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

    /* The tablet contains this panel, so it stays within the frame at any zoom or dock size. */
    .menu {
        position: absolute;
        top: calc(100% + 9px);
        left: 0;
        z-index: 35;
        width: 292px;
        max-height: min(620px, calc(100vh / var(--scale) - var(--bar-height) - 40px));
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

    .menu-host {
        flex: none;
        position: relative;
    }
    .find-host {
        position: relative;
        flex: 1;
        min-width: 0;
        max-width: 680px;
    }
    .find-host .find {
        width: 100%;
    }
    .mast-name img {
        width: 34px;
        height: 36px;
        object-fit: contain;
    }
    .name, .rank {
        max-width: 100%;
        overflow: hidden;
        text-overflow: ellipsis;
    }
    @media (max-width: 880px) {
        .tablet.narrow:not(.docked) {
            width: 100%;
            height: 100%;
            margin: 0;
            border-radius: 0;
        }
    }
</style>
