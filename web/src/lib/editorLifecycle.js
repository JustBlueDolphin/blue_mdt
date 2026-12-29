const editors = new Set()
export function registerEditor(editor) { editors.add(editor); return () => editors.delete(editor) }
export function discardEditors() { for (const editor of [...editors]) editor.discard() }
// A publication marker must follow a confirmed snapshot of this exact report.
// A missing editor is not equivalent to an editor with no outstanding changes.
export async function saveEditor(owner, docType, id, timeout = 10000) {
    const editor = [...editors].find(e => e.docType === docType && e.id === String(id) && e.heldBy(owner) && !e.ended)
    const ready = () => editor && editors.has(editor) && editor.heldBy(owner) && !editor.ended &&
        editor.status === 'ready' && editor.canEdit && !editor.draft && !editor.parked
    if (!ready()) throw new Error('The narrative is not ready. Check your access and any unsent edits, then try again.')
    // A parked update can outlive this request. Stop waiting without discarding the queued text.
    let timer
    try {
        await Promise.race([editor.save(), new Promise((_, reject) => {
            timer = setTimeout(() => reject(new Error('Save has not been confirmed. Keep the report open and retry.')), timeout)
        })])
    } finally { clearTimeout(timer) }
    if (!ready() || editor.journal || editor.updates.pending.length) {
        throw new Error('The narrative changed while it was saving. Check the latest text and save again.')
    }
}
// Before a workflow change locks the text, send even the last keystroke.
export async function flushEditors(owner) {
    for (const editor of [...editors]) {
        if (!editor.heldBy(owner)) continue
        if (editor.status !== 'ready' || editor.draft || editor.parked) throw new Error('editor_not_ready')
        await editor.flush()
    }
}
export async function closeEditors(notice, timeout = 2000) {
    let timer
    try {
        const kept = await Promise.race([drainEditors(), new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('close_timeout')), timeout) })])
        if (kept) notice('Unsent edits were kept as drafts so the MDT could close. Reopen the document to restore them.', 'error')
    } catch {
        notice('Unsent edits were kept as drafts so the MDT could close. Reopen the document to restore them.', 'error')
        discardEditors()
    } finally { clearTimeout(timer) }
}
/**
 * Leaves every editor (owner undefined), or releases a closing tab's holds: a session another tab still holds
 * stays open. Each leave is bounded. Resolves true when some unsent edits were kept as a draft.
 */
export async function drainEditors(owner) {
    const list = [...editors].filter(editor => owner === undefined || editor.heldBy(owner))
    const kept = await Promise.all(list.map(editor => owner === undefined ? editor.leave() : editor.releaseOwner(owner)))
    return kept.some(Boolean)
}

export async function refreshOrClose(refresh, close) {
    try { await refresh() } catch { await close() }
}
