// Who is using the MDT, set from mdt.session when it opens. Pages read it; only App writes it.
export const session = $state({
    open: false,
    // Writes and editor holds follow the signed-in character. Read caches also
    // follow generation, which changes on ordinary per-record invalidations.
    identity: 0,
    generation: 0,
    policyGeneration: 0,
    /** 'mdt' or 'public' (the civilian portal) */
    mode: null,
    me: null,
    perms: [],
    departments: [],
    recordTypes: [],
    modules: [],
    upload: { capture: false },
    unread: 0,
    layout: null,
    since: 0,
})

let permSet = new Set()

export function setSession(mode, data) {
    session.identity++
    session.generation++
    Object.assign(session, {
        mode,
        policyGeneration: data.policyGeneration ?? session.policyGeneration,
        me: data.me ?? null,
        perms: data.perms ?? [],
        departments: data.departments ?? [],
        recordTypes: data.recordTypes ?? [],
        modules: data.modules ?? [],
        upload: data.upload ?? { capture: false },
        unread: data.unread ?? 0,
        layout: data.layout ?? null,
    })
    permSet = new Set(session.perms)
}

/** Whether the viewer holds a permission in some active department. Only hides UI: the server decides. */
export function can(permission) {
    if (!permission) return true
    // The session includes every registered permission for a superadmin.
    // Disabled modules have no registered actions, even for administrators.
    // Read session.perms so callers re-run when the session changes.
    return session.perms.length > 0 && permSet.has(permission)
}

export const department = (id) => session.departments.find((d) => d.id === id)
export const recordType = (name) => session.recordTypes.find((t) => t.name === name)
