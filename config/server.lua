-- Stock Qbox release settings. Made with AI for blue_mdt.
-- Server only. Grant blue_mdt.admin to trusted administrators in your ACE rules.
return {
    -- Optional links to blue_dispatch. A switch on either resource can disable a link.
    dispatchIntegration = {
        enabled = true,
        liveBoard = true,
        permissions = true, -- allows Dispatch to request MDT role checks when set to 'required'
        shortcuts = true,
        reports = true,
        shareReports = true, -- one shared draft per incident instead of one per author
        syncUpdates = true,
        medical = true,
        beds = true,
        status = true,
        callsigns = true,
        bulletins = true,
        plateFlags = true,
        stockVehicles = true, -- Qbox registration fallback when blue_vin is absent
    },

    superAdmin = {
        ace = 'blue_mdt.admin',
        citizenids = {},
    },

    -- New departments get one automatic base role. Assign Supervisor and Command to people.
    -- Completed job seeds are left alone; incomplete jobs resume on startup. Later edits belong in the MDT.
    seed = {
        jobOverrides = { lawyer = 'lawyer', judge = 'doj' },
        jobTypes = { leo = 'police', doj = 'doj', ems = 'ems', gov = 'civil' },
        colours = { police = '#1971c2', bcso = '#a0782c', sasp = '#2f9e44', judge = '#7048e8', lawyer = '#495057', ambulance = '#e03131', cityhall = '#b08900', hospital = '#0c8599' },
        shortCodes = { police = 'LSPD', bcso = 'BCSO', sasp = 'SASP', judge = 'DOJ', lawyer = 'LAW', ambulance = 'EMS', cityhall = 'CITY', hospital = 'PILLBOX' },
        -- Qbox grades and boss status do not confer MDT administration.
    },

    -- Whole dollars per Qbox paycheck. Runtime overrides never rewrite shared/jobs.lua.
    policeGrades = { maxPayment = 10000 },

    -- Who may share records with whom when nothing more specific is set on the Management page, by
    -- department type: owner type -> viewer types. Every department always sees its own records.
    defaultSharing = {
        police = { police = true, doj = true },
        doj = { police = true, doj = true },
        ems = {},
        civil = {},
    },

    -- Department types with owner authority (edit, access, seal, delete) over the built-in ownerless record
    -- types. Read reach is unaffected. Fixed at registration; restart to change. 'department' and 'tag'
    -- records have none on purpose: they change only through management (super-admins).
    stewards = {
        person = { 'police', 'doj' },
    },

    -- Pasted image URLs must be https and on one of these hosts (exact match; list each CDN hostname). false allows any https host.
    -- Returned upload URLs must pass the same allowlist.
    imageHosts = {
        'files.arksercdn.com', 'r2.fivemanage.com',
        'imgur.com', 'i.imgur.com',
    },

    upload = {
        -- Keep the Images or Media token private with `set blue_mdt_arkser_key "..."` in server.cfg.
        -- Existing FiveManage installations can keep their server-only key.
        convar = 'blue_mdt_arkser_key',
        legacyConvar = 'blue_mdt_fivemanage_key',
        endpoint = 'https://api.arkser.com/api/v3/file/base64',
        -- For a custom CDN, set imageHost and include that exact host in imageHosts above.
        imageHost = 'files.arksercdn.com',
        legacyImageHost = 'r2.fivemanage.com',
        encoding = 'jpg',
        quality = 0.85,
        maxBytes = 4 * 1024 * 1024,
        -- Seconds between two captures by one player.
        cooldown = 8,
    },

    limits = {
        -- Largest callback payload a client may send, in bytes of JSON.
        payloadBytes = 16 * 1024,
        -- Callbacks per player: a burst, refilled at this many per second.
        burst = 30,
        perSecond = 8,
        -- Rows per page, at most.
        pageSize = 50,
    },

    docs = {
        maxRooms = 64,
        maxRoomsPerPlayer = 12,
        transferBytes = 4 * 1024 * 1024,
        idleSeconds = 120,
        -- One update from an editor, in bytes (base64).
        updateBytes = 48 * 1024,
        -- A whole document, in bytes of Yjs state.
        docBytes = 768 * 1024,
        -- Updates per editor: a burst, refilled at this many per second.
        burst = 40,
        perSecond = 15,
        -- Seconds between saving a changed document, and between two revision snapshots of it.
        saveEvery = 1,
        revisionEvery = 300,
        -- Editors in one document at once.
        maxEditors = 12,
        -- Full-document snapshots sent to one player: a burst in bytes, refilled at the latent send rate.
        snapshotBurst = 2 * 1024 * 1024,
        snapshotPerSecond = 200000,
    },
}
