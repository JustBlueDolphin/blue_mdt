<script>
    // The shared document editor. Every long text in the MDT uses it.
    //   <Editor doc="report.body" id={report.id} />            live co-editing (read-only when the viewer may not edit)
    //   <Editor doc="report.body" id={report.id} readonly />   the stored render, no room joined
    // `doc` is a document type registered on the server with mdt.doc(name, { record, view, edit }).
    import { untrack } from 'svelte'
    import { session as viewer } from '../../session.svelte.js'
    import { Editor } from '@tiptap/core'
    import StarterKit from '@tiptap/starter-kit'
    import Collaboration from '@tiptap/extension-collaboration'
    import CollaborationCaret from '@tiptap/extension-collaboration-caret'
    import { Placeholder } from '@tiptap/extensions'
    import { errorText } from '../../api.js'
    import { time } from '../../format.js'
    import { toast } from '../../ui.svelte.js'
    import DocView from '../DocView.svelte'
    import Icon from '../Icon.svelte'
    import Presence from './Presence.svelte'
    import { RefNode, refSuggestions } from './refs.js'
    import { openSession } from './session.svelte.js'

    let { doc, id, owner, readonly = false, onAppendReady, placeholder = 'Write here. @ names a person, # links a record.', minHeight = 160, class: className = '' } = $props()

    let element = $state()
    let session = $state(null)
    let editor = $state(null)
    let tick = $state(0) // bumps on every transaction so the toolbar shows active marks
    let attempt = $state(0)
    const suggest = $state({ open: false, items: [], index: 0, rect: null, prefix: '@', loading: false, pick: null })

    function dropEditor() {
        if (editor) session?.views.delete(editor)
        editor?.destroy()
        editor = null
    }

    // Hold the document's shared session (another tab may hold it too), then build the editor on its Yjs doc.
    // Rejoins when doc/id change or after a refusal. Unmounting releases the hold; the last one leaves (bounded).
    // Record refreshes replace the containing object even when the document is unchanged.
    // Key the hold by its identity so saving a title does not disconnect a writer mid-sentence.
    const roomKey = $derived(readonly ? null : JSON.stringify([viewer.identity, doc, id, owner, attempt]))
    $effect(() => {
        if (!roomKey) return
        const { session: current, release } = untrack(() => openSession(doc, id, owner))
        session = current
        return () => {
            if (session === current) { dropEditor(); session = null }
            release().then(kept => kept && toast('Your unsent edits were kept as a draft. Reopen the document to restore them.', 'error'))
        }
    })

    $effect(() => {
        if (!session || session.status !== 'ready' || !element || editor) return
        const s = session
        let pending = false
        editor = new Editor({
            element,
            editable: s.canEdit,
            extensions: [
                StarterKit.configure({ undoRedo: false, heading: { levels: [1, 2, 3] }, link: { openOnClick: false, autolink: true, protocols: [], isAllowedUri: (url) => /^https:\/\//.test(url) } }),
                Placeholder.configure({ placeholder }),
                Collaboration.configure({ document: s.ydoc, field: 'default' }),
                CollaborationCaret.configure({ provider: { awareness: s.awareness }, user: { name: s.me?.name, color: s.me?.colour } }),
                RefNode,
                refSuggestions(suggest),
            ],
            onTransaction: ({ editor: view }) => {
                // Blur can dispatch during a read-only transition or teardown.
                if (pending) return
                pending = true
                queueMicrotask(() => {
                    pending = false
                    if (view === editor && !view.isDestroyed && !s.ended) tick++
                })
            },
            onUpdate: ({ transaction }) => {
                if (!transaction.getMeta('y-sync$')) s.markTyping()
            },
        })
        s.views.add(editor)
    })

    // Edit rights can change while open (roles, duty, the record's access).
    $effect(() => {
        if (editor && session) editor.setEditable(session.canEdit)
    })

    // A template must target this tab's editable view, even when the same
    // document is open elsewhere. Withdraw the action as soon as editing stops.
    $effect(() => {
        const ready = onAppendReady
        if (!ready || !editor || session?.status !== 'ready' || !session.canEdit) return
        const view = editor
        ready(text => {
            if (view !== editor || view.isDestroyed || !view.isEditable || session?.ended || !session?.canEdit) return false
            const blocks = text.split(/\r?\n/).map(line => ({
                type: 'paragraph', content: line ? [{ type: 'text', text: line }] : [],
            }))
            return view.chain().focus('end').insertContent(blocks).run()
        })
        return () => ready(null)
    })

    // A refused change or a closed room.
    $effect(() => {
        if (!session || (session.status !== 'error' && session.status !== 'closed') || !session.error) return
        const reason = session.error
        if ((session.status === 'closed' && reason === 'idle') || reason === 'bad_update' || reason === 'read_only') {
            toast(reason === 'idle' ? 'Editor reconnected after inactivity.'
                : reason === 'read_only' ? 'This document is read only now. Your unsent edits were kept as a draft.'
                : 'The server refused a change. The editor reconnected and kept your edits as a draft.', 'info')
            attempt++
            return
        }
        if (session.status === 'closed' && editor) {
            dropEditor()
            if (element) element.innerHTML = ''
        }
        if (session.status === 'error' && editor) {
            toast(errorText(reason), 'error')
            editor.setEditable(false)
        }
    })

    function restoreDraft() {
        if (editor && session?.restoreDraft(editor.schema)) toast('Your kept edits were restored.', 'success')
    }

    async function save() {
        try {
            await session?.save()
            toast('Saved', 'success')
        } catch (err) {
            toast(errorText(err), 'error')
        }
    }

    function onkeydown(event) {
        if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 's') {
            event.preventDefault()
            if (session?.canEdit) save()
        }
    }

    // The list hangs in the tablet, which is scaled and its own frame: from screen pixels to its pixels.
    function place(rect) {
        const frame = element.closest('.tablet').getBoundingClientRect()
        const zoom = element.currentCSSZoom ?? 1
        const at = frame.bottom - rect.bottom > 300 * zoom ? `top: ${(rect.bottom - frame.top) / zoom + 4}px` : `bottom: ${(frame.bottom - rect.top) / zoom + 4}px`
        return `left: ${(rect.left - frame.left) / zoom}px; ${at}`
    }

    const active = (name, attrs) => (tick, editor?.isActive(name, attrs) ?? false)

    const TOOLS = [
        { icon: 'bold', title: 'Bold (Ctrl+B)', run: (c) => c.toggleBold(), is: 'bold' },
        { icon: 'italic', title: 'Italic (Ctrl+I)', run: (c) => c.toggleItalic(), is: 'italic' },
        { icon: 'underline', title: 'Underline (Ctrl+U)', run: (c) => c.toggleUnderline(), is: 'underline' },
        { icon: 'strike', title: 'Strikethrough', run: (c) => c.toggleStrike(), is: 'strike' },
        { icon: 'heading', title: 'Heading', run: (c) => c.toggleHeading({ level: 2 }), is: 'heading' },
        { icon: 'list', title: 'Bullet list', run: (c) => c.toggleBulletList(), is: 'bulletList' },
        { icon: 'ordered', title: 'Numbered list', run: (c) => c.toggleOrderedList(), is: 'orderedList' },
        { icon: 'quote', title: 'Quote', run: (c) => c.toggleBlockquote(), is: 'blockquote' },
    ]
</script>

{#if readonly}
    <DocView {doc} {id} class="overflow-y-auto {className}" />
{:else}
    <div class="paper {className}" role="presentation" {onkeydown}>
        <div class="flex flex-none flex-wrap items-center gap-0.5 border-b border-line px-2 py-1.5">
            {#if session?.canEdit}
                {#each TOOLS as tool (tool.icon)}
                    <button class="tool" class:on={active(tool.is)} title={tool.title} aria-label={tool.title} onclick={() => tool.run(editor.chain().focus()).run()}>
                        <Icon name={tool.icon} size={16} />
                    </button>
                {/each}
                <button class="tool" title="Save a revision (Ctrl+S)" aria-label="Save" onclick={save}><Icon name="save" size={16} /></button>
            {:else if session?.status === 'ready'}
                <span class="label flex items-center gap-1.5 px-1"><Icon name="eye" size={14} /> Read only</span>
            {/if}
            <div class="ml-auto flex items-center gap-3">
                {#if session?.savedAt}<span class="text-xs text-dim">Saved {time(session.savedAt)}</span>{/if}
                {#if session}<Presence members={session.members} typing={session.typing} me={session.me} />{/if}
            </div>
        </div>

        {#if session?.storageFailed}
            <p class="px-4 py-2 text-[13px] text-danger" role="alert">Device storage unavailable. Save before restarting.</p>
        {/if}
        {#if session?.parked}
            <p class="border-b border-line px-4 py-2 text-[13px] text-muted" role="status">The server is full right now. Your edits are kept and will be sent automatically.</p>
        {/if}
        {#if session?.draft && session.status === 'ready' && session.canEdit && editor}
            <div class="flex items-center justify-between gap-3 border-b border-line px-4 py-2" role="status">
                <span class="text-[13px] text-muted" aria-live="polite">
                    {session.missingHistory
                        ? 'Earlier edits are missing. Your draft is still saved. Retry after the document syncs or reopen it.'
                        : 'Some of your edits did not reach the server. They were kept.'}
                </span>
                <span class="flex gap-3">
                    <button class="label hover:text-text" onclick={restoreDraft}>{session.missingHistory ? 'Retry restore' : 'Restore'}</button>
                    <button class="label hover:text-text" onclick={() => session.dropDraft()}>Discard</button>
                </span>
            </div>
        {:else if session?.draft && session.status === 'ready' && !session.canEdit}
            <p class="border-b border-line px-4 py-2 text-[13px] text-muted" role="status">Some of your edits did not reach the server before this document became read only. They are kept and can be restored when you may edit it again.</p>
        {/if}

        <div class="relative min-h-0 flex-1 overflow-y-auto px-5 py-4" style="min-height: {minHeight}px">
            {#if session?.status === 'error' && !editor}
                <p class="text-sm text-danger">{errorText(session.error)}</p>
            {:else if session?.status === 'closed' && session.error}
                <p class="text-sm text-danger">{errorText(session.error)}</p>
            {:else if session?.status !== 'ready' && !editor}
                <p class="text-sm text-dim">Opening…</p>
            {/if}
            <div class="doc h-full" bind:this={element}></div>
        </div>
    </div>

    {#if suggest.open && suggest.rect && (suggest.items.length || suggest.loading)}
        <div class="fixed z-50 flex max-h-72 w-72 flex-col overflow-y-auto bg-window p-1.5" style={place(suggest.rect)} role="listbox">
            {#each suggest.items as item, i (item.type + item.id)}
                <button class="flex flex-col px-3 py-1.5 text-left" class:sel={i === suggest.index} onmousedown={(e) => (e.preventDefault(), suggest.pick?.(item))}>
                    <span class="text-sm font-semibold">{item.title}</span>
                    <span class="text-xs opacity-70">{item.subtitle ?? item.type}</span>
                </button>
            {:else}
                <p class="px-3 py-2 text-xs text-dim">Searching…</p>
            {/each}
        </div>
    {/if}
{/if}

<style>
    .tool {
        display: grid;
        place-items: center;
        width: 31px;
        height: 30px;
        border-radius: 6px;
        color: var(--text-muted);
    }

    .tool:hover {
        background: var(--surface-hover);
        color: var(--text);
    }

    .tool.on {
        background: var(--chosen);
        color: #fff;
    }
</style>
