<script module>
    // Line icons on a 24 grid. Modules may use any name here; add new ones to this list.
    export const ICONS = {
        palette: '<path d="M13.2 3a9 9 0 1 0-1.6 17.9c2.6.1 3.1-1.7 2.3-3.1-1.1-1.9.1-3.6 2.2-3.4h1.1c5.8.1 5.6-10.2-4-11.4z"/><path d="M7 11h.1M9.6 7.4h.1m4 .1h.1m3 3.1h.1" stroke-width="2.6"/>',
        signal: '<path d="m6 22 6-15 6 15M8 18h8M10 13h4M7 4a6 6 0 0 0 0 7m10-7a6 6 0 0 1 0 7M4 1a10 10 0 0 0 0 13M20 1a10 10 0 0 1 0 13"/><circle cx="12" cy="7" r="1.6" fill="currentColor"/>',
        board: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16m6-16v16M3 11h6m6 2h6"/>',
        home: '<path d="m3 10 9-8 9 8v11h-6v-7H9v7H3z"/>',
        more: '<path d="M5 12h.1M12 12h.1M19 12h.1" stroke-width="3.5"/>',
        pin: '<path d="m14 3 7 7-3 1-4 4-1 5-9-9 5-1 4-4zM3 21l6-6"/>',
        menu: '<path d="M3.5 6h17M3.5 12h17M3.5 18h17"/>',
        text: '<path d="M3 19 8.5 5 14 19M5 14.5h7M15.5 19l3-8 3 8M16.6 16.3h3.8"/>',
        help: '<circle cx="12" cy="12" r="9"/><path d="M9.3 9.2a2.8 2.8 0 1 1 4 2.6c-.8.4-1.3 1-1.3 2M12 17.2v.1"/>',
        dock: '<rect x="3" y="4" width="18" height="16"/><path d="M14 4v16"/>',
        dashboard: '<path d="M4 4h7v7H4zM13 4h7v4h-7zM13 10h7v10h-7zM4 13h7v7H4z"/>',
        users: '<circle cx="9" cy="8" r="3.5"/><path d="M3 20c0-3.5 2.7-6 6-6s6 2.5 6 6"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18 14c2 .7 3 2.8 3 6"/>',
        user: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7"/>',
        badge: '<path d="M12 3l7 3v5c0 5-3.5 8.5-7 10-3.5-1.5-7-5-7-10V6z"/><path d="M9 12l2 2 4-4"/>',
        shield: '<path d="M12 3l7 3v5c0 5-3.5 8.5-7 10-3.5-1.5-7-5-7-10V6z"/>',
        tag: '<path d="M3 12V4h8l10 10-8 8z"/><circle cx="7.5" cy="8.5" r="1.5"/>',
        search: '<circle cx="11" cy="11" r="6"/><path d="M16 16l5 5"/>',
        bell: '<path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4z"/><path d="M10 21h4"/>',
        x: '<path d="M6 6l12 12M18 6L6 18"/>',
        plus: '<path d="M12 5v14M5 12h14"/>',
        edit: '<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="M13 7l4 4"/>',
        trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>',
        lock: '<rect x="5" y="11" width="14" height="9"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
        eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
        history: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5M12 7v5l3 3"/>',
        link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/>',
        camera: '<path d="M3 7h4l2-3h6l2 3h4v13H3z"/><circle cx="12" cy="13" r="4"/>',
        image: '<rect x="3" y="4" width="18" height="16"/><circle cx="9" cy="10" r="2"/><path d="M21 16l-5-5-9 9"/>',
        left: '<path d="M15 5l-7 7 7 7"/>',
        right: '<path d="M9 5l7 7-7 7"/>',
        down: '<path d="M5 9l7 7 7-7"/>',
        check: '<path d="M5 12l5 5L20 7"/>',
        alert: '<path d="M12 4 21 20H3z"/><path d="M12 10v4.5M12 17v.5"/>',
        file: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 12h6M9 16h6"/>',
        clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/>',
        radio: '<rect x="4" y="9" width="16" height="12"/><path d="M8 9l9-5M8 15h.01M13 13h4M13 17h4"/>',
        at: '<circle cx="12" cy="12" r="4"/><path d="M16 12v1.5a2.5 2.5 0 0 0 5 0V12a9 9 0 1 0-3.5 7.1"/>',
        hash: '<path d="M5 9h15M4 15h15M10 3 8 21M16 3l-2 18"/>',
        external: '<path d="M14 4h6v6M20 4l-9 9"/><path d="M18 14v6H4V6h6"/>',
        power: '<path d="M12 3v9"/><path d="M6.3 6.3a8 8 0 1 0 11.4 0"/>',
        car: '<path d="M3 16v-4l2-5h14l2 5v4z"/><path d="M3 16v3h3v-3M18 16v3h3v-3M3 12h18"/>',
        gavel: '<path d="M13 5l6 6M10 8l6 6M11.5 6.5l-6 6M3 21h10"/><path d="M8 11l-5 5"/>',
        folder: '<path d="M3 5h7l2 3h9v12H3z"/><path d="M3 10h18"/>',
        box: '<path d="M3 7l9-4 9 4v10l-9 4-9-4z"/><path d="M3 7l9 4 9-4M12 11v10"/>',
        book: '<path d="M4 4h7a2 2 0 0 1 2 2v14a2 2 0 0 0-2-2H4z"/><path d="M20 4h-7v16a2 2 0 0 1 2-2h5z"/>',
        bold: '<path d="M7 4h6a4 4 0 0 1 0 8H7zM7 12h7a4 4 0 0 1 0 8H7z"/>',
        italic: '<path d="M14 4h-4M14 20h-4M14 4l-4 16"/>',
        underline: '<path d="M7 4v7a5 5 0 0 0 10 0V4M5 20h14"/>',
        strike: '<path d="M4 12h16M16 6a4 4 0 0 0-4-2c-2.5 0-4 1.3-4 3.2M8 18a4 4 0 0 0 4 2c2.5 0 4-1.3 4-3.2"/>',
        list: '<path d="M9 6h11M9 12h11M9 18h11M4 6h.01M4 12h.01M4 18h.01"/>',
        ordered: '<path d="M10 6h10M10 12h10M10 18h10M4 4v4M3 18h3l-3-3.5a1.5 1.5 0 1 1 3-1"/>',
        quote: '<path d="M6 17h4v-6H5V7h5M15 17h4v-6h-5V7h5"/>',
        heading: '<path d="M6 4v16M18 4v16M6 12h12"/>',
        save: '<path d="M5 3h11l3 3v15H5z"/><path d="M8 3v5h7V3M8 21v-7h8v7"/>',
        dot: '<circle cx="12" cy="12" r="4" fill="currentColor" stroke="none"/>',
    }
</script>

<script>
    let { name, size = 18, stroke = 2, class: className = '' } = $props()
</script>

<svg class={className} viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" stroke-width={stroke} stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    {@html ICONS[name] ?? ICONS.dot}
</svg>
