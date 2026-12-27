const editors = new Set()
export function registerEditor(editor) { editors.add(editor); return () => editors.delete(editor) }
export function discardEditors() { for (const editor of [...editors]) editor.discard() }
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
