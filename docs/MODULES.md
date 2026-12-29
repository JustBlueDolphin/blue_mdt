# Writing a blue_mdt module

**Made with AI** for the MDT updates. See [Quick start](QUICKSTART.md) to rebuild this release.

Never copy, translate or paraphrase ps-mdt (code, SQL, markup or wording). Don't open its repo.

## 1. What a module is

A module named `reports` is two folders and one line:

```
modules/reports/                      server + client half (Lua, SQL)
    server.lua                        required: registers everything (runs once at start)
    <part>.lua                        optional: parts of a big server.lua (see below)
    client.lua                        optional: client-side code (blips, commands, events)
    sql/001.sql, 002.sql, ...         optional: your tables, numbered, run once each
web/src/modules/reports/              the NUI half (Svelte 5)
    index.js                          required: exports the pages (picked up automatically)
    *.svelte                          your pages and components
config/modules.lua                    the one line: add 'reports' to the list
```

You own those folders. Do not edit anything else in the resource. If you need a change in the foundation
(`server/core`, `web/src/lib`, `client/`), ask for it instead of making it, unless your brief says otherwise.

The module name is `[a-z0-9_]+`. Every callback is staged until the module loads successfully; failed modules expose no callbacks.
Every callback the module registers must start with `<name>.`.
Permission and record-type names are free but should read naturally (`reports.view`, record type `report`).

**Big files.** Above roughly 400 lines, split `server.lua` by subject, the way `management`, `courts`,
`legislation` and `server/core/docs.lua` do it: `server.lua` keeps the permissions, record types and small
helpers, puts what the parts need in one local table `shared`, and ends with
`require('modules.courts.hearings')(shared)` for each part, in order. A part is a file that returns
`function(shared) ... end`. A part that makes something for a later part sets it on `shared`. Two traps: a value that is
*reassigned* later must be passed as a table or a function, not as a copy, and nothing private may be left
where another file can `require` it (that is why a part returns a function, not a table).

## 2. How it loads

`server/init.lua` at resource start:

1. Runs core migrations (`sql/*.sql`), seeds missing departments for configured Qbox jobs, converts legacy departments once and loads the directory. A core startup error leaves access closed.
2. For each name in `config/modules.lua`, in order: runs `modules/<name>/sql/NNN.sql` that have not run yet,
   then `require 'modules.<name>.server'`. While your file loads, everything you register is tagged with your
   module. If your migration or your file errors, your module is skipped and the rest still load.
3. Seeds the default grants of permissions registered for the first time (section 5).
4. Sets `mdt.ready`. Before that, opening the MDT answers `starting`.

`client/init.lua` requires `modules/<name>/client.lua` when it exists, for every listed module.

The NUI shows a module's pages only when the server loaded that module (the session lists loaded modules)
and the viewer holds the page's permission. Removing the line from `config/modules.lua` switches the
whole module off; its tables stay.

## 3. SQL migrations

- Files are `modules/<name>/sql/001.sql`, `002.sql`, ... Numbers are consecutive; a gap stops the run.
- Each file is recorded in `blue_mdt_migrations`; each completed statement is recorded separately in
  `blue_mdt_migration_steps`. SQL-error retries resume at the failed statement. DDL and its progress marker
  cannot be crash-atomic in MariaDB: inspect schema after a process crash in that narrow window. Never edit
  a shipped migration; add the next number.
- Allowed statements: `CREATE TABLE [IF NOT EXISTS] blue_mdt_* (...)`, `ALTER TABLE blue_mdt_*`
  (ADD/MODIFY/CHANGE/DROP, **no RENAME**), `CREATE [UNIQUE] INDEX ... ON blue_mdt_*`, and single-table
  `INSERT [IGNORE] INTO`, `UPDATE`, `DELETE FROM blue_mdt_*`. No joins, comma target lists, aliases,
  subqueries, cross-table references, qualified names or executable comments. The whole file is checked
  before any statement runs. Keep migrations simple; the tokenizer intentionally accepts a limited subset.
  Also rejected: reads of tables that do not start with `blue_mdt_`, `INSERT ... TABLE`, `CREATE ... LIKE`, external engines or
  connections and `DATA/INDEX DIRECTORY`. Engines: InnoDB, Aria, MyISAM.
- Name tables `blue_mdt_<module>_<thing>`, e.g. `blue_mdt_reports`, `blue_mdt_reports_people`.
- Use `ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`, stable preallocated ids (for example `VARCHAR(64)` UUIDs)
  and `DATETIME ... DEFAULT CURRENT_TIMESTAMP`. Statements are split on `;` outside quotes; `--` comments work.
- You do not need columns for department, author, visibility, ACL or tags: the foundation keeps those for
  every record (section 6).
- Existing installations use the [one-time role conversion](../modules/management/README.md#upgrading-existing-departments). Keep released migrations intact.

## 4. Server: the `mdt` facade

```lua
local mdt = require 'server.mdt'
```

That one table is the whole server API. The pieces you will use:

| Field | What it is |
| --- | --- |
| `mdt.permission(name, label, description, options)` | Register a permission (section 5) |
| `mdt.callback(name, options, handler)` | Register an NUI callback (section 7) |
| `mdt.record(name, def)` | Register a record type (section 6) |
| `mdt.doc(name, def)` | Register a live document field (section 8) |
| `mdt.can(actorOrSource, permission, record?, opts?)` | The one access check |
| `mdt.filter(actor, permission, recordType, rows, idField?)` | Keep the rows the actor may see |
| `mdt.sqlFilter(actor, permission, recordType, alias?)` | A WHERE fragment for paginated SQL |
| `mdt.actor(source)` | The actor (who the player is to the MDT), or nil |
| `mdt.granting(actor, permission)` | Department ids where the actor holds it now |
| `mdt.sourceOf(citizenid)` | Online player source, or nil |
| `mdt.records` | `create`, `update`, `delete`, `lock`, `envelope(s)`, `forget`, `info`, `type`, `types`, `typeList`, `VISIBILITY` |
| `mdt.loaded(name)` | Whether a module loaded. It reads `mdt.modules` (the loaded list) when called; that list is nil while modules load |
| `mdt.system()` | Only while your server.lua loads: your module's system writer (section 6, "Workflow actions") |
| `mdt.revisions` | `save(actor, type, id, snapshot, { summary })`, `list`, `get` |
| `mdt.audit` | `log(actor, { action, permission?, result?, record?, details? })`, `diff(a, b)` |
| `mdt.tags` | `of(type, id)`, `set(actor, type, id, ids)`, `get`, `all`, `usable(actor)`, `usableBy(actor, tag)`, `view(tag)` |
| `mdt.validate` | Untrusted input helpers (section 7) |
| `mdt.push(source, event, data)` / `mdt.broadcast(event, data, filter?)` | Live updates to open MDTs |
| `mdt.broadcastRecord(type, id, event, data)` / `mdt.readers(type, id)` + `mdt.pushActors(actors, event, data)` | Live updates that name a record: only to actors who may view that record now. For a delete, capture `readers` before and `pushActors` after |
| `mdt.notify.send(citizenid, { kind, title, body?, link? })` | The bell (and ox_lib notify if closed) |
| `mdt.stats.define(key, def)` / `mdt.stats.provide(key, fn, permission?)` | Dashboard figures |
| `mdt.upload.purpose(name, { permission })` / `mdt.upload.send(dataUri, filename)` | Photos (section 11) |
| `mdt.units` | `list(deptIds?)`, `visible(actor)`, `statusOf(actor)`, `profile(cid)`, `saveProfile`, `changed()` |
| `mdt.members` | `of(deptIds, citizenidOrIds?)`, `batch(ids)`, `get(citizenid)`: members online or not; `forget(citizenid)` drops one cached entry |
| `mdt.directory` | Detached read-only snapshots: `all()`, `get(id)`, `role(id)`, `forJob(job, grade)`, `summary()` |
| `mdt.sharing` | Read-only `allows(type, owner, viewer)`, `ownersVisibleTo(type, departments)`, `matrix(type)` |
| `mdt.access` | `describe`, `setAccess`, `accessRights`, `isPublic`, `publicIds` |
| `mdt.refs` | `search`, `resolve`, `backlinks` |
| `mdt.docs` | `html(actor, docType, id)`, `canRead(actor, def, id)`, `publicHtml(html)`, `type(name)`, `lock(docOrRecordType, id, fn)` (rooms are rechecked automatically after policy changes) |
| `mdt.config` / `mdt.shared` | `config/server.lua` / `config/shared.lua` |

### Management capability and trusted code

Raw `api`, `departments`, `permissions` and sharing writes are absent from the normal facade.
While `modules/management/server.lua` loads, it explicitly acquires `local admin = mdt.management()`.
Only that loader can acquire the capability. It includes department, permission, sharing, category,
tag and API services. Keep it private to the trusted loader.
Management callbacks must still check registered management permissions and local ownership with
`mdt.can`; possessing the capability does not authorise the caller. Never expose raw primitives to NUI.
Do not require `server.core.*` from modules: core code uses those private files, modules use only the facade.
The facade has document read helpers and checked tag helpers, not the room lifecycle (`leaveAll`, `recheck`) or the
tag reload: `policy.changed` schedules the recheck of the rooms concerned, so callbacks never call it. Unchecked `records.store` was
removed entirely. Use checked mutations for domain records and checked access/tag helpers for ACLs.

### The actor

`mdt.actor(src)` returns (cached, rebuilt on job/duty/role changes):

```lua
{
    source, citizenid, name, job, grade, gradeLabel, onduty,
    superadmin = bool,              -- in game only, configured ACE ('blue_mdt.admin') or configured character ID
    memberships = { [deptId] = { active, rank, roles = { [roleId] = true }, admin, viaJob } },
    departments = { deptId, ... },  -- ACTIVE memberships only, primary first
    primary = deptId?,              -- the job's department, else the first active one
    member = bool,                  -- has any membership, active or not
}
```

The active Qbox job must meet the department’s minimum grade to activate job-scoped assignments and
any automatic base role. Previously unrestricted assignments retain their own scope. A current FiveM player is required.
Each department’s duty rules apply to its assignments.
Only active departments can grant permissions. A denial on a held role still counts while off duty.
Use `mdt.can` for authorisation. Neither the Qbox grade nor a role’s delegation priority implies a grant.

### Officers and units

- Use `mdt.members` and the officer envelope to resolve ownership for multi-job staff. The roster’s SQL
  projection must match the server lookup, including individual assignments and job scope.
- Profile writes are checked on the officer record: `officers.manage` for others, `officers.callsign` /
  `officers.photo` for oneself. Both reach only the owning department, need `.seal` on sealed officers, obey denies, and are
  rechecked after the callsign query. `profile.can` uses the same checks.
- `mdt.units.profile(cid)` returns a copy. `saveProfile` runs one save per person at a time, writes first and
  publishes (cache, member caches, state bag, push) only after the write succeeded; it raises on failure.
  Saving also drops the member display cache.
- Callsigns are unique in SQL (NULL means none); a duplicate-key error is `callsign_taken`.

## 5. Permissions

```lua
mdt.permission('reports.edit', 'Edit reports', 'Change reports written by their department.', {
    category = 'Records',                       -- group on the Management page (default: module name)
    default = { police = 0, doj = false },      -- seed the police base role once
})
```

- Name them `resource.action`. Use these actions where they fit, because the access rules know them:
  `view`, `list`, `search`, `read` (reads: not audited unless the record is guarded), `create`, `edit`,
  `delete`, `access` (change ACL and tags), `approve`, `seal` (see and seal sealed records of that resource), `publish` (make public).
- `default` maps a department type (`police`, `doj`, `ems`, `civil` or `lawyer`) to an initial role.
  For fresh departments, `0` selects the department base, `1` or `2` selects Supervisor, and `3` or higher
  selects Command. These numbers select seed roles only. They never test a player’s grade or role priority.
- Omit a default or use `false` for no direct grant. The server records each permission seed once per
  department. It leaves existing rules alone and skips a missing seed role. Check converted and custom
  departments in **Permissions** when adding a module.
- A named role’s direct grants and denials combine with **Everyone**. No role inherits another role’s rules.
  An explicit denial on any applicable role overrides grants, department administrator defaults and named
  or author reads. Department administrator access is local. A server super-admin can bypass the access
  policy in game. Module-specific workflow checks still apply.
- Rights of a module that is switched off stay in the database, unused, until it is switched on again. They do not
  count anywhere: the Management page and its rule "you can only give what you hold yourself" look at registered
  permissions only.

### `mdt.can`

```lua
mdt.can(a, 'reports.create')                              -- holds it in some active department
mdt.can(a, 'reports.view', { type = 'report', id = 12 })  -- ...and may see that record
mdt.can(src, 'reports.edit', envelope, { silent = true }) -- no audit row (use for list filtering)
```

Returns `ok, reason` with reason `no_access | no_permission | not_found | restricted`. Non-read checks are
audited, and so is every view of a restricted or sealed record. The NUI hiding a button is never the check:
every callback that changes data calls `mdt.can` with the record.

## 6. Records: access, tags, history

A record type is anything that can be restricted, tagged, referenced with `#`/`@`, or shown as a chip.

```lua
mdt.record('report', {
    label = 'Incident report',
    permission = 'reports',            -- the resource: checks use 'reports.view', 'reports.seal', ...
    prefix = '#',                      -- '#' records, '@' people; nil = not referencable in the editor
    icon = 'file', colour = '#ffa94d', -- chip look (icon names: web/src/lib/components/Icon.svelte)
    route = { page = 'report', param = 'id' },  -- the NUI page that opens one
    info = function(ids)               -- REQUIRED: titles for chips and backlinks, batch
        local out = {}
        for _, row in ipairs(MySQL.query.await('SELECT id, title FROM blue_mdt_reports WHERE id IN (?)', { ids }) or {}) do
            out[tostring(row.id)] = { title = row.title, subtitle = ('Report %d'):format(row.id) }
        end
        return out
    end,
    search = function(actor, query, limit)  -- for @/# and Ctrl+K; return candidates, access is filtered for you
        ...
        return { { id = 12, title = 'Shots fired, Grove St', subtitle = 'Report 12' } }
    end,
    publicInfo = nil,                  -- optional: titles on public pages, when different from info
    envelope = nil,                    -- optional: supply access yourself instead of blue_mdt_records
    hideRevisions = nil,               -- optional: function(id) -> true withholds the whole revision history
})
```

`hideRevisions` is for history that must go once the record changes, e.g. a vehicle whose VIN is scratched
(earlier snapshots still hold it). The core `records.revisions` and `records.revision` callbacks call it after
their read and answer `restricted` when it returns true. It may await; return true when unsure.

Calling `mdt.record` again with an existing name merges fields (e.g. the people module adds a `route` to
the core `person` type). Core types: `person` (@, citizens), `department` (#), `tag` (#), and `officer` (@,
from the officer module). `person` is ownerless; its steward department types come from
`config/server.lua` `stewards.person` (default police and DOJ) and are fixed at its one registration.
`department` and `tag` records have no stewards: only super-admins (through management) change them.

### Creating, filtering, deleting

Every record has an **envelope**: owning department, author, visibility, ACL and tags.

```lua
-- Choose an ID before inserting; the domain row and envelope commit atomically.
local id = serverGeneratedId -- e.g. a UUID; validate it with mdt.validate.id
local ok, err = mdt.records.create(a, 'report', id, {
    { query = 'INSERT INTO blue_mdt_reports (id, title) VALUES (?, ?)', values = { id, title } },
}, { visibility = 'internal' })
if not ok then return nil, err end

local ok, err = mdt.records.update(a, 'report', id, {
    { query = 'UPDATE blue_mdt_reports SET title = ? WHERE id = ?', values = { title, id } },
})
-- delete(a, type, id, domainStatements) similarly commits all cleanup together.
```

- Visibility: `public` (anyone, civilian portal included), `internal` (departments the sharing rules allow
  to see this type), `restricted` (record access list, author and `.seal` holders), or `sealed` (only
  named people and `.seal` holders). Record and category restrictions remain in force at each report stage.
- Department sharing (Management page, defaults in `config/server.lua` `defaultSharing`) decides which
  departments may READ another department's records. Edit/delete/seal/access need the owning department
  or explicit per-record people/role/department grants, plus the action permission. A named reader gets
  read access only unless they also hold the requested mutation permission, and that permission must reach
  the owning department: being named, also in a sealed ACL, or shared with never gives more than reading.
- `.access` is a right of its own: nothing else includes it. Changing the ACL of a sealed record also needs
  `.seal`, and creating a record with an explicit ACL needs `.access`. `mdt.tags.set` rechecks the live actor, `.access` and
  `.seal` after reading the current tags, right before the transaction.
- Lists: page in SQL with `mdt.sqlFilter` joined on `blue_mdt_records`, then run `mdt.filter` on the page
  to audit protected rows actually returned. Reuse the complete predicate, including record and tag ACLs,
  for counts and pagination.

```lua
local where, params = mdt.sqlFilter(a, 'reports.view', 'report', 'r')
params[#params + 1] = page.perPage
params[#params + 1] = page.offset

local rows = MySQL.query.await([[SELECT x.id, x.title FROM blue_mdt_reports x
    JOIN blue_mdt_records r ON r.record_type = 'report' AND r.record_id = x.id
    WHERE ]] .. where .. ' ORDER BY x.id DESC LIMIT ? OFFSET ?', params)
rows = mdt.filter(a, 'reports.view', 'report', rows)
```

  `where` is built by the foundation from fixed fragments; never concatenate your own values into SQL.
- Deleting: `mdt.records.delete(a, 'report', id, domainStatements)` checks delete/seal rights, removes
  the envelope, tags, documents, mentions and history transactionally, and closes live rooms.
- Create rejects existing envelopes and requires create/publish/seal rights. Update checks existence,
  ownership, edit/seal rights. Both reject separate tag writes: use `mdt.tags.set` / `records.setTags` callback. Update cannot
  change ownership, ACL or visibility; use the access callback. Never insert the domain row beforehand.
- Missing envelopes return not_found. A custom `envelope(id)` must prove the domain record exists and
  derive live ownership; stored department/author never replace custom ownership. ACL departments,
  roles and people are unions of live defaults and stored additions; visibility and minRank are overrides.
  Tags come from the tag relation. Implement `envelopes(ids)` for batch reads; custom envelopes are cached
  until a matching record or actor invalidation. Never mutate a returned envelope: its private brand is provenance,
  not permission. Returned envelopes and tags are copies; altering them cannot change cached policy. Unbranded tables passed to `can` are reloaded by type/id; arbitrary rows are not authority.
- **Phase 2 SQL rule:** persist real envelopes in `blue_mdt_records` using checked `records.create` for
  new record types; do not invent a custom default provider for ordinary reports/cases/warrants. Join
  those rows for `sqlFilter`, using the identical predicate for count and page. The built-in person and
  officer types are exceptions for external Qbox entities. Any new external custom type must supply
  and review a SQL projection matching its live default ownership, existence and ACL unions before
  using paginated `sqlFilter`; the built-in officer projection is in `modules/roster/server.lua`.
  Applying `sqlFilter` directly to its stored overrides is forbidden.
- Re-registering an existing record type may change only `route`, `icon`, `colour`, `search`.
  Policy fields (`permission`, `envelope(s)`, `info`, etc.) are immutable and rejected.

- After changing a record's fields, call `mdt.records.forget(type, id)` if your type supplies its own
  `envelope`, so the cache drops it.

### Records without an owner: stewards

A record without an owning department (a citizen, a vehicle) gives departments read access only. A type may
name stewards at its first registration: `stewards = { 'police' }`, department **types**, not IDs or role names.
Active members of those types can then use their own grants and admin defaults for write, delete, access, publish and seal
on ownerless records; checked update and delete use the same rule. Stewards never override an explicit deny, a missing
permission, visibility or tag restrictions, and get no authority over records another department owns. The
declaration cannot change afterwards. Super-admins bypass policy.

### Workflow actions, the record lock and system writes

```lua
-- Inside modules/records, only non-police submissions enter review.
local common = require 'modules.records.common'
local ok, err = mdt.docs.lock('report', id, function()
    return mdt.records.update(a, 'report', id, statements, {
        action = 'approve',                    -- checks reports.approve
        check = function(live, env)
            local status, direct = common.liveReport(id, env)
            if direct or status ~= 'submitted' then return false, 'bad_status' end
            if env.author == live.citizenid then return false, 'own_report' end
            return true
        end,
    })
end)
```

- `action` is any registered action of the type's permission resource except `view`, `list`, `search`,
  `read`, `create`, `delete`, `access`, `seal` and `publish` (those answer `bad_action`). Everything else is
  unchanged: the owning department (or a steward on ownerless records), deny-wins, `.seal` on sealed
  records, `use_setAccess` for envelope changes, one transaction, `policy.changed`, and an audit row that
  names the permission.
- `check(a, env)` runs under the record lock after the envelope read and before the permission checks. It
  may await. If policy moved while it ran, the envelope read and the check run again (two tries, then
  `stale`). Its `false, reason` is returned as the error. Put the status, the other side of a link and any
  extra module permission there: nothing awaits between it and the transaction except the checks.
  `create` takes the same `check`.
- `mdt.records.lock(type, id, fn, ...)` runs `fn` holding that record's lock, the one that checked
  create/update/delete, `records.setAccess` and tag changes hold. It is reentrant for its holder, so `fn`
  may call `mdt.records.update` on the same record. Use it for read-modify-write instead of a lock of your
  own. Never lock a second record inside it, and never take it from a `canEdit` predicate: two callers
  locking in opposite orders wait forever.
- A record type may declare `onAccess = function(id, beforeAcl, afterAcl) return statements end`. Its
  statements run in the same transaction as every access save (`records.setAccess`, the Access panel), under
  the record lock. Use it to keep module bookkeeping that is derived from the ACL in step.
- `mdt.records.lockMany({ { type, id }, ... }, fn, ...)` holds several records' locks, taken in sorted
  order, so it never deadlocks against another `lockMany`. Use it when an invariant spans records, such as
  an evidence link to a non-police report locked for review. Lock both sides, recheck both, then write. Call it
  holding no record lock. Inside it, updates on any listed record are reentrant.
- `local system = mdt.system()` (only while your server.lua loads; keep it local) returns
  `system.update(type, id, statements, { reason, check? })` for writes that no player authorises, such as a
  status after a verified payment. It works only on record types your module registered (`not_owner`),
  needs an existing envelope (`not_found`) and a reason (`reason_required`), and refuses any statement
  naming a foundation table (`core_table`). That stops accidental envelope writes only: modules are trusted
  SQL authors, the writer runs your statements as given, and anyone holding the closure can use it after
  load. Keep it local, never return it from an export, and make your statements target the `id` you pass,
  because the lock, invalidation and audit name that record. It takes the record lock, calls `policy.changed` and audits `record.system` with the reason
  (actor name `System (<module>)`). It takes no actor, and no callback data reaches it unless your code
  passes it: call it only after your own server-side verification, never with ids or statements chosen by
  the client.

### Access, tags and history are generic

Core callbacks work for every registered type, so you write no code for them:
`records.access`, `records.setAccess`, `records.setTags`, `records.revisions`, `records.revision`,
`refs.backlinks`. In the NUI, `<RecordTools type="report" id={id} bind:tags canEdit />` shows tags, Access
and History. `<Backlinks type="report" id={id} />` shows "Mentioned in".

Save a revision whenever your module changes a record's editable fields, and audit it:

```lua
local before = { title = old.title, status = old.status }
local after = { title = title, status = status }
local changes = mdt.audit.diff(before, after)
if changes then
    mdt.revisions.save(a, 'report', id, after, { summary = 'Status changed' })
    mdt.audit.log(a, { action = 'reports.edit', record = { type = 'report', id = id }, details = changes })
end
```

An audit row has a NULL result when the entry gives none.

## 7. Callbacks

```lua
mdt.callback('reports.list', { perm = 'reports.view' }, function(a, data)
    local page = mdt.validate.page(data, 25)          -- page, perPage (capped), offset
    ...
    return mdt.validate.pageResult(rows, total, page) -- { rows, total, page, perPage }
end)
```

- The NUI calls it as `call('reports.list', { ... })`; the client relays to `lib.callback` `blue_mdt:reports.list`.
- Before your handler runs, the foundation has checked: the player is an active member of a department
  (or super-admin), holds its declared registered `perm`, is under the rate limit,
  and sent at most `maxBytes` of JSON (default 16 KB) as a table.
- Every callback MUST declare `perm = 'registered.permission'`, or `custom = true, reason = '...'`, or
  `public = true, reason = '...'`. Missing/unknown permissions error during registration. `custom` means
  the handler explicitly checks its record or caller-owned session policy; it is not an access bypass.
  Public handlers get `(source, data)` and return only public data. Options also include `offDuty = true`
  and `maxBytes`. Only active members (or superadmins) pass the default gate; `offDuty` relaxes duty only.
- Client-to-server traffic MUST use `mdt.callback`. Net events/exports bypass its membership, duty,
  rate, size and permission gate and are not rolled back on module-load failure. Any unavoidable
  alternative must resolve `mdt.actor(source)` (exports require an explicitly resolved caller), check
  `mdt.can` for every record, enforce rate/size/duty, and recheck after awaits itself. Register such
  handlers only after successful initialization. Never accept an actor/envelope supplied by a client.
- Internal `api.inventory()` lists committed policies only;
  failed staged registrations are absent. Review every custom handler's record/caller checks.
- Recheck authorization after SQL awaits before returning protected content. Actors carry a session
  generation; stale actors fail checks even if the same source logs into another character.
- Declare `read = true` on every callback whose handler only reads. The wrapper stamps the policy epoch
  (`policy.epoch`: any record ACL/visibility/tag/sharing change or envelope invalidation) before your
  handler runs; if it moved by the time you return, the whole reply is rebuilt once, then refused as
  `stale`. That covers everything you accumulated across awaits, not just the last item. Never set it on a
  handler that writes: it may run twice. Writers recheck after their own awaits (see `tags.set`). All core
  read callbacks declare it (references, record access and revisions, tags, units, notifications, document
  render/public, dashboard, roster, officer profile).
- **`stale` means "not sure", not "no".** `records.envelope(s)` and `members.get/batch/of` return a second
  value `stale` when something changed while they were reading. Retry; never treat it as absence or as a
  refusal. Live authorisation retries before it closes a session or changes an edit right.
- A read with several steps rechecks after its last await: backlinks recheck the target and each source document,
  public reference titles are rechecked after their info query, the dashboard lists units after the figures.
- Record changes recheck only their own rooms, actor changes only that source. Audit rows of guarded reads are
  deduplicated by character, actor generation and permission. The version maps behind invalidation reset with their epoch and are bounded.
- Return the data, or `nil, 'error_code'`. Errors thrown are caught and logged; the NUI gets `server_error`.
  Codes the NUI already explains: `no_permission`, `restricted`, `not_found`, `bad_request`, `too_large`,
  `rate_limited`. Add your own and give them text in the page.
- **Never trust the client.** Re-read records from the DB by id, check `mdt.can(a, perm, record)`, take
  amounts and citizenids from the server side, and validate every field:

| `mdt.validate.` | Returns (or nil) |
| --- | --- |
| `text(v, max, allowEmpty?)` | trimmed, control chars removed, UTF-8 safe, cut at `max` |
| `int(v, min?, max?)` | integer in range |
| `bool(v)` | true/false (never nil) |
| `enum(v, { a = true })` | v when it is a key |
| `citizenid(v)` / `id(v)` | shape only (not proof it exists) |
| `colour(v)` | `#rrggbb` |
| `list(v, max, each)` | array of `each(item)` results, deduplicated |
| `imageUrl(v)` | HTTPS URL with exact allowed host, no user-info or non-443 port |
| `page(data, default)` / `pageResult(rows, total, page)` | pagination |
| `like(text)` | `%escaped%` for LIKE |
| `json(text, fallback)` | decoded JSON column |

## 8. Live documents (the shared editor)

Any long text (report body, case notes, a bill, a ruling, an SOP) is a document field:

```lua
mdt.doc('report.body', { label = 'Report', record = 'report', view = 'reports.view', edit = 'reports.edit', public = false })
```

```svelte
<Editor doc="report.body" id={report.id} />            <!-- live co-editing, read only without edit rights -->
<Editor doc="report.body" id={report.id} readonly />   <!-- stored render, no room joined -->
<DocView doc="report.body" id={report.id} />           <!-- same as readonly -->
```

- The record must exist (and have its envelope) before anyone opens its document.
- The server checks `view` on join and `edit` on join and every update, re-checks open rooms when roles,
  duty or the record's access change, rate-limits and size-caps updates, and stamps each editor's real name
  and colour on their caret.
- The optional `canEdit` predicate checks workflow state after the normal edit permission. In the Records
  module, `common.reportContent` allows police reports in **Draft** or **Published** and non-police
  reports in **Draft** or **Returned**. See [report workflow](../modules/records/README.md#report-workflow).

  ```lua
  local common = require 'modules.records.common'
  mdt.doc('report.body', { record = 'report', view = 'reports.view', edit = 'reports.edit',
      canEdit = function(_, id) return common.reportContent(id) end })

  -- A non-police submission freezes editing. Recheck the owner and stage inside the record lock.
  local ok, err = mdt.docs.lock('report', id, function()
      return mdt.records.update(a, 'report', id, statements, { check = canSubmit })
  end)
  ```

  `canEdit` runs on join (read only or editable), on every recheck, on Ctrl+S and on every update. An error
  in it counts as false. `mdt.docs.lock(docOrRecordType, id, fn)` holds the record lock and every document
  room of that record. It saves what the rooms already accepted, runs `fn`, then rechecks every editor
  before releasing. Updates sent meanwhile wait, and are refused (`read_only`) once `canEdit` is false, so
  nothing commits after the change. `fn` may call checked mutations on that record (they call
  `policy.changed`). A status change made outside the lock still stops the next update, but loses the
  ordering with updates already in flight. Keep `canEdit` cheap and lock-free.
- An editor that turns read only with unsent edits keeps them. They become that document's draft (as for a
  refused merge), a notice says so, and the editor reopens the server's copy read only. The draft is
  offered for restore when that character may edit the document again. Without unsent edits the editor
  just turns read only. Reading, closing the tab and closing the MDT keep working.
- One live session per character, mode and document in the NUI: every `<Editor>` of the same document
  (two tabs, a panel) shares it, and only the last one to unmount leaves the room. A replacement session
  joins after the previous one's leave settled, and cleanup only ever removes its own receiver.
- Join -> ready -> ack installs the receiver before delivery and resynchronises edits during handshake.
  Client updates are chunked/acked; pending edits survive retry and drain before save, leave and close.
  Edits are never dropped: a full server (`memory_limit`/`too_large`) parks them with a notice and resends
  them later; a refused merge or a forced close keeps them as a draft that the next editor of that document
  offers to restore (reconciled onto the current document under the new session's own client ID).
  Drafts belong to the character and mode that wrote them. If earlier edits are missing, Restore keeps
  the original journal intact. Retry after the missing edits sync. Before a workflow locks editable text,
  call `saveEditor(tab.key, docType, id)` with the mounted editor. A folded or unresolved draft blocks the action.
  Leaving (tab close, unmount, MDT close) waits
  at most two seconds; after that the unsent edits become a draft and retries stop.
  If the page itself hangs, the client's watchdog frees the mouse after three seconds.
  Candidate schema validation and room/memory quotas run server-side. Init/save/close serialize per room;
  document, mentions and revision commit together, and only saved generations become clean.
- Saved every 1 s (Yjs state, sanitised HTML, plain text, references); a revision is written every 5 min,
  on Ctrl+S and when the last editor leaves. The stop handler does not await SQL; the one-second
  checkpoint bounds the usual restart window, but abrupt shutdown or a DB outage can still lose unpersisted work. Revisions of a document are under the document type
  (`<Revisions type="report.body" id=... />`).
- `@`/`#` chips are stored as `{ type, id }` only. Titles are resolved per viewer; no access shows
  "Restricted". Mentions carry a protected doc reference: delivery/list access is rechecked, including
  offline recipients. Subjects with no access receive no relationship disclosure.
- What the server does with a live session, for whoever works on `server/core/docs/`:
  - `docs.join` whose access read stays stale answers `stale`, which the client retries with backoff; only a
    definite refusal is `restricted`. Joining again with the same client ID returns the same token and sends no snapshot.
  - `docs.ready` sends one full snapshot per token, drawn from a byte budget per player
    (`docs.snapshotBurst`, `docs.snapshotPerSecond`). Updates relayed during the handshake may arrive before
    the snapshot; Yjs merges them. Live packets carry the room token; a policy change does not drop them.
  - The sender's edit right is resolved again from its live actor for every update. `session_changed` and `stale` are
    transient: the client backs off, stays editable, keeps the frozen transfer and resends the same sequence,
    which the server acknowledges once. Capacity refusals keep the room, the member and the sequence.
  - `bad_update` sends `docReject` and the session is made anew. Refused merges count per player across tokens:
    three in a minute close the session and block rejoining that document for 30 seconds.
  - A room's claimed Yjs client IDs are released when their player leaves or replaces them; IDs that already
    have content in the document stay unclaimable.
  - Relays use silent checks; joins, renders and saves are audited. The size limit is `config.docs.docBytes`, passed to collab
    on open and apply; `LIMITS.doc` in `web/collab` is only the default when it runs alone.
- For search, read `blue_mdt_documents.text` (`doc_type`, `record_id`). For HTML server-side use
  `mdt.docs.html(actor, docType, id)`, which checks both parent and document view permissions. Set `public = true` only for documents that may
  render on the civilian portal (`docs.public` strips chips that are not public).

## 9. Dashboard figures

The dashboard defines `reports.week`, `units.active`, `warrants.open`, `bolos.open`. Fill the one you own:

```lua
mdt.stats.provide('warrants.open', function(a)
    return { value = count, previous = lastWeek, hint = '2 expiring today' }
end, 'warrants.view')
```

`mdt.stats.define(key, { label, order, tone })` adds a new slot. Keep providers cheap (one COUNT with
`mdt.sqlFilter`, never a list captured before an await). `dashboard.overview` is a `read` callback: a
policy change during any provider rebuilds every figure once; a second change refuses the reply as `stale`.

### What waits for me

The lists on the start page ("My reports", "Hearings today", "For my signature"). Add your own from your `server.lua`:

```lua
require('modules.dashboard.work').provide(module, heading, recordType, query, permission?)
```

- `query(a, since, view, recordType, permission)` returns up to six rows `{ id, note? }` in the order to show.
  `since` is the start of this shift (Unix seconds) for "new since my last shift"; `view` is the type's view permission.
  Filter in SQL with `mdt.sqlFilter`, as `modules/dashboard/providers.lua` does for the built-in lines, otherwise the
  six rows may be ones this officer cannot see and the list comes out short.
- The start page does the rest: module loaded, `<type>.view` and the optional `permission` on every record, titles through
  the same resolver as chips, a click opens the type's `route`, an empty list does not show, an error hides only that list.
- `modules.dashboard.work` and `server.mdt` are the only things a module may `require` from outside its own folder.

## 10. Live updates

- Server: an event that carries a record id goes through `mdt.broadcastRecord(type, id, event, data)`. It checks
  each open MDT's current actor against that record (deny, seal, ACL), so a sealed record's id never reaches
  someone who can't open it. For a delete, call `local readers = mdt.readers(type, id)` before deleting and
  `mdt.pushActors(readers, event, data)` after: a player who switched character meanwhile gets nothing.
  `mdt.broadcast(event, data, filter)` with a general-permission filter is only for events without record ids.
  Name events `<module>.<thing>`. Send ids, not records: the page reloads what it may see.
- NUI: `$effect(() => onPush('reports.changed', reload))` (the returned function unsubscribes).
- The unread badge counts the latest 200 protected notifications and is cached per policy and actor
  generation; older protected ones stay available in the paginated list.
- Core events: `units.changed` (status, callsign, duty), `notifications.changed`, `policy.changed` (invalidate session/reference data).

## 11. Photos and uploads

```lua
mdt.upload.purpose('evidence.photo', { permission = 'evidence.edit' })
```

```svelte
<ImageField purpose="evidence.photo" bind:value={photo} onchange={save} />
```

**Take photo** requires a running `screencapture` resource and a private `blue_mdt_arkser_key`
or legacy `blue_mdt_fivemanage_key`. The server checks the registered permission and sends the
image to [Arkser](https://arkser.com/docs/guides/uploading-files/images). The NUI receives a
capability flag and the checked URL. Keep tokens and player identifiers out of client data and upload metadata.
**Paste link** validates an existing HTTPS URL without uploading a copy. Check `mdt.validate.imageUrl(url)`
and the caller's record permissions again when storing either kind of link.

## 12. The client half

`modules/<name>/client.lua` runs on every client at start. Use it for blips, commands, ox_target options or
game events. Things you can use:

- `exports.blue_mdt:Open({ page = 'report', params = { id = 12 } })`, `OpenPortal(page)`, `Close()`, `IsOpen()`.
- Events `blue_mdt:client:opened` / `blue_mdt:client:closed` (mode `'mdt'` or `'public'`).
- Player state bags `mdtStatus` and `mdtCallsign` (replicated; other resources may read them).
- A new NUI message from Lua: `require('client.nui').send('<module>.<event>', data)`, handled in the page
  with the kit's `onMessage`. Prefer server pushes (section 10) where you can.

## 13. The NUI half

`web/src/modules/<name>/index.js`:

```js
export default {
    pages: [
        { id: 'reports', title: 'Reports', icon: 'file', load: () => import('./Reports.svelte'), permission: 'reports.view', nav: { section: 'Records', order: 100 } },
        // No nav: opened from a list, a chip or a link with params.
        { id: 'report', title: 'Report', icon: 'file', load: () => import('./Report.svelte'), permission: 'reports.view', tabTitle: (p) => `Report ${p.id}` },
    ],
}
```

- `normalize(params)` maps aliases of one record to a canonical form, so it opens in one tab (the officer
  page turns your own `{ citizenid }` into `{}`, My profile). Saved layouts are normalized and deduplicated.
- `create: [title, permission, button text?]` on a page makes the key `N` press that page's own create button.
- Page ids are global; prefix them sensibly. `mode: 'public'` puts a page in the civilian portal only,
  `'both'` in both; default is the MDT.
- Nav sections in use: `General` (10–99), `Records` (100–199), `People` (200–299), `Department` (300–399).
  Add `Vehicles`, `Dispatch`, `Courts`, `Legislation` as needed, with an order range of your own.
- A page component gets `{ params, tab }`. Every open page is a tab and stays mounted while other tabs are
  shown. `setTitle(tab.key, 'Report 12')` renames the tab; `open('report', { id: 12 })` opens another.
- Pages and the editor stay lazy-loaded, and nothing uses backdrop blur (it costs frames in the game).
- Talk to the server with `call(name, data)` from `$lib/api.js`: it resolves with your handler's data and
  rejects with an `MdtError` (`errorText(err)` gives the sentence). Show errors with `toastError(err)`.

Shared pieces (import from `$lib/...`):

| Import | Use |
| --- | --- |
| `api.js` | `call`, `onPush`, `errorText`, `MdtError` |
| `session.svelte.js` | `session` (me, departments, recordTypes...), `can(perm)`, `department(id)` |
| `router.svelte.js` | `open(page, params)`, `openLink({ page, params })`, `close()`, `setTitle` |
| `refs.js` | `openRecord(type, id)`, `resolveRef`, `forgetRefs` |
| `ui.svelte.js` | `toast(text, tone)`, `toastError(err)`, `confirm({ title, body, confirm, danger })` |
| `format.js` | `date`, `time`, `dateTime`, `ago`, `status`, `money(n)`, `limit(value, min, max)` (the sentence for a wrong number, or null) |
| `components/DataTable.svelte` | server-paginated table: `columns`, `load({ page, perPage })`, `key`, `cell` snippet, `onrowclick`; `bind:this` then `.reload()` |
| `components/SearchInput.svelte` | debounced search box (`onsearch`) |
| `components/TextField`, `TextArea`, `Select`, `Field` | form fields (`bind:value`, `label`, `error`) |
| `components/RecordPicker.svelte` | pick people/records via refs.search: `types={['person']}`, `multiple` |
| `components/TagPicker.svelte`, `TagChip.svelte` | tags (only usable ones offered) |
| `components/RefChip.svelte` | a clickable reference chip |
| `components/editor/Editor.svelte`, `DocView.svelte` | the shared document editor / viewer |
| `components/RecordTools.svelte`, `AccessEditor`, `Revisions`, `Backlinks` | access, tags, history, mentions |
| `components/ImageField.svelte` | photo capture or pasted link |
| `components/Modal.svelte` | a dialog (Escape closes the top one). Typed fields come back by themselves; `draftKey={false}` switches that off, a text gives the form its own name |
| `components/StatusPill`, `StatusPicker`, `Avatar`, `Icon`, `Pagination` | small parts |
| `$kit` | `Button` (`filled`, `accent`, `subtle`, `danger`; avoid `outline`, it collides with Tailwind), `Toggle`, `Segmented`, `HintBar`, `Key` |

Use the MDT's existing `page`, `card`, `head`, `facts`, `row` and `sub` styles. Keep headings in sentence case.
Use Watch MDT’s shared charcoal surfaces, amber accents, border radius and text colours. The top
hamburger menu uses `nav` entries. Global search opens a dropdown by the tabs. Link callsign edits to
**My profile**. Pair status colours with labels. Check wrapping at narrow widths and both text sizes around Normal.
See [PD Command](../modules/pd/README.md) for an example of a directory and a detail panel that work together when docked.

## 14. Other resources

- Server exports: `exports.blue_mdt:IsReady()`, `exports.blue_mdt:Can(source, permission, record?)`.
  A module may add exports from its `server.lua` (`exports('Alert', fn)`); document them in the README.
- Guard calls into other resources with `GetResourceState(name) == 'started'`. Never list a server-only
  resource in `dependencies` (players get dropped on join).

## Security checklist for module authors

- Register every permission, including `.access`, `.publish` and `.seal` when the type supports them.
  Declare `perm` on every callback, or an explicit public/custom policy with a meaningful reason.
- Use checked `records.create/update/delete` with parameterised domain statements in the same transaction.
  Never write an envelope directly, overwrite one on create, or treat missing records as unrestricted.
- Check the record envelope for every read/write, including search, counts, chips, history and exports.
  Documents require BOTH parent and document view permissions. Audit guarded data actually returned.
- Sharing is read-only. Department admin authority is local and obeys denies. ACL/tag management needs
  `.access`, with `.seal` as well for sealed records; public transitions need `.publish`.
- Reauthorise after awaits; publish only ids in invalidation pushes. Protect notification references and
  reauthorise at delivery/read time. Do not cache restricted titles across session/policy generations.
- Lazy-import pages and the editor (`LazyPage` + `load: () => import(...)`), pass `owner={tab.key}` to the
  editor, page/filter/count lists in SQL, virtualise long lists and use no backdrop blur.
- Keep SQL migrations inside the allowlist. Test failure and retry, multiple departments, job switches,
  direct denials, Everyone grants, sealed records and missing or deleted IDs.

Made with AI.
