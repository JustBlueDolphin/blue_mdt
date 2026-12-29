# Bulletins, notices and SOPs

**Made with AI** — The department notices workflow, accompanying tests and bulletin preview access fixes in this module were implemented with AI assistance.

The bulletin board supports pinning, categories and optional expiry. SOPs have a working draft, frozen releases and acknowledgement tracking. They use the shared document editor. **Notices** are plain-text shift updates with a separate, department-only audience and read receipts. A publisher can require staff to acknowledge a notice before continuing to use the MDT.

The code is in `modules/bulletins/` and `web/src/modules/bulletins/`.

## Daily notice workflow

1. At the start of a shift, check **Notices** on the dashboard. It shows the unread count and up to three recent items. **View all** opens the inbox. Use **For me**, **Unread**, **Acknowledged** or a title search to find an active notice.
2. Open the text to record a read receipt. Only the active recipient's foreground view does this. A required notice also needs an explicit **Acknowledge** for that version. Multiple required notices appear one at a time, oldest first.
3. **Escape** and **Close MDT** leave the MDT without acknowledging. The notice returns next time if it still applies. If the check fails, use **Try again** or close the MDT. The check retries automatically.
4. To publish, use **Notices → New notice**. Choose the department and either all staff or one exact role. Add a title (120 characters) and message (4,000 characters). Pick **8h**, **24h**, **7 days**, **Never** or a local date and time up to 366 days ahead.
5. For a mandatory change, enable **Require acknowledgement** and verify the audience and expiry before selecting **Publish blocking notice**. Publishing to your own audience also requires your acknowledgement.
6. Use **Manage** to track reads and outstanding acknowledgements, including notices for other roles in your department. **New version** keeps earlier text and receipts and starts fresh tracking for its audience. **Withdraw** ends delivery immediately. **Archive** includes expired and withdrawn notices. Open a notice to browse earlier versions.

The tracker compares receipts with the current eligible roster, including offline staff. It considers all held jobs and individual assignments. The live check uses the active job and individual assignments. The roster can change when staff move roles. Readers who leave the audience retain their historical receipt. They do not count as awaiting a response. A read receipt records that the client displayed the text. It does not establish that the reader understood it.

## Permissions

These are initial direct grants in fresh departments. The base role uses the department’s short name. Review saved rules under **Permissions → Bulletins and SOPs**. The global **Everyone** baseline is separate.

| Permission | Initial role | What it allows |
| --- | --- | --- |
| `bulletins.view` | Every department’s base | Read the department board, shared bulletins and notices addressed to you |
| `bulletins.notices` | Police and EMS Command, DOJ Supervisor | With view, manage and track department notices |
| `bulletins.block` | Police, DOJ and EMS Command | With both permissions above, publish, revise or withdraw a blocking notice |
| `bulletins.create` / `bulletins.edit` | Police, DOJ and EMS Supervisor | Post or change bulletins |
| `bulletins.pin` | Police and EMS Command, DOJ Supervisor | Pin or unpin with `bulletins.edit` |
| `bulletins.delete` | Police and EMS Command, DOJ Supervisor | Delete a bulletin |
| `bulletins.access` / `.seal` / `.publish` | None | Manage visibility and tags, sealing or public release |
| `sops.view` | Every department’s base | Read released versions and acknowledge them |
| `sops.create` / `sops.edit` | Police and EMS Command, DOJ Supervisor | Start SOPs or edit details and drafts |
| `sops.release` | Police, DOJ and EMS Command | Release a new version with `sops.edit` |
| `sops.acks` | Police, DOJ and EMS Supervisor | Check who has acknowledged the current version |
| `sops.delete` | Police, DOJ and EMS Command | Delete an SOP with every version and acknowledgement |
| `sops.access` / `.seal` / `.publish` | None | Manage visibility and tags, sealing or public release |

### Board and SOP access

- Deny wins.
- Sharing is read-only, so a department that reads another's bulletins through sharing can never edit, pin, release or delete them.
- Writes need the owning department.
- A new record goes to the department the poster asked for, but only if the poster may create there. Otherwise it goes to their primary department.

### Notice access and recovery

Notices require an open staff MDT and a live on-duty Qbox job. The server checks the character, active job, minimum grade for membership, duty and permissions. A role-specific notice reaches only holders of that exact role for the active membership. Sharing, public visibility, role priority and matching permissions never expand the audience. A manager outside the audience can review a notice without adding a personal receipt.

The staff shell checks outstanding notices on entry and after policy changes or publication. It refreshes at expiry and periodically to recover missed events. An incoming requirement keeps the open workspace mounted and makes its controls inaccessible while the notice is displayed. The server also calls `modules.bulletins.notices.blocked(a)` before normal work. Closing, signing, going off duty and finishing an already authorised document save remain available. Public and off-duty sessions have no staff queue. A super-admin can recover a mistaken publication without being blocked.

### Notice persistence and callbacks

Migration `sql/002.sql` creates `blue_mdt_bulletins_notices` and `blue_mdt_bulletins_notice_receipts`. The server serialises writes per notice with `mdt.records.lock`. A revision supersedes its preceding version and inserts the new one in a single transaction. The receipt key is the notice ID, version and server-resolved citizen ID. Repeated requests keep the first read and acknowledgement timestamps. Old, withdrawn or expired versions cannot receive new receipts.

Each callback below uses the `bulletins.notices.` prefix.

| Callback | Purpose |
| --- | --- |
| `pending` | Count the caller's outstanding versions and return just the first required text and server time. |
| `meta` | Return departments the caller can manage, their roles and the blocking privilege in each. |
| `list` | Page active, unread, acknowledged, managed or archived notices with an optional title query. |
| `get` | Read the latest authorised version by ID. Managers can also request an earlier version. |
| `publish` | Create a notice or send the existing ID and base version to publish a revision. Ownership cannot move. |
| `withdraw` | Retire the specified current version. |
| `read`, `acknowledge` | Record the caller's own read or acknowledgement against an ID and version. Acknowledgement requires a prior read. |
| `receipts` | Page the selected version's roster, totals, reads, outstanding responses and acknowledgements for a manager. |

Publication, withdrawal, first read and first acknowledgement create audit entries with the department, notice ID, version and audience metadata. The audit omits the text and roster. `bulletins.noticesChanged` refreshes managers and affected audiences, including a previous audience whose access changed. `bulletins.noticeReceipts` refreshes managers. Neither message includes the notice ID, text or member identities. The local `bulletins.myNotices` event refreshes the reader's inbox and dashboard.

## Record types and documents

- `bulletin`: prefix `#`, icon bell, route `bulletin?id=`. Rows are in `blue_mdt_bulletins`.
- `sop`: prefix `#`, icon book, route `sop?id=`. Rows are in `blue_mdt_bulletins_sops`.
  - Released versions are frozen copies of the draft's server render, in `blue_mdt_bulletins_sop_versions`.
  - Acknowledgements are stored per version in `blue_mdt_bulletins_sop_acks`.
- `bulletin.body`: the bulletin text. Viewing needs `bulletins.view`, editing needs `bulletins.edit`.
- `sop.body`: the SOP's working draft, **for editors only**. Both viewing and editing need `sops.edit`. Readers only ever see released versions.

## Board and SOP callbacks

| Callback | What it does |
| --- | --- |
| `bulletins.meta` | Bulletin categories, and the departments where the viewer may post or pin. Needs `bulletins.view`. |
| `bulletins.sops.meta` | SOP categories, and the departments where the viewer may start SOPs. Needs only `sops.view`. |
| `bulletins.list {page, category, query, expired}` | Server-paginated with `sqlFilter`. Pinned first, then newest. Rows have a text excerpt with reference tokens removed. |
| `bulletins.get {id}` | Details, tags, department, visibility, and `can{edit,pin,delete,access}` |
| `bulletins.create {title, category, expiresAt, pinned, department}` | Expiry is in unix seconds, at most a year ahead (`bad_expiry`) |
| `bulletins.update {id, title, category, expiresAt}` | Edit a bulletin |
| `bulletins.pin {id, pinned}` | Pin or unpin |
| `bulletins.delete {id}` | Delete a bulletin |
| `bulletins.sops.list {page, category, query, pending}` | `pending` lists released versions the viewer hasn't acknowledged |
| `bulletins.sops.get {id}` | Details, the viewer's acknowledgement, and `can{edit,release,acks,delete,access}` |
| `bulletins.sops.versions {id, page, perPage}` | Released versions, newest first, server-paged |
| `bulletins.sops.version {id, version}` | The frozen HTML of one released version |
| `bulletins.sops.create {title, code, category, requireAck, department}` | Start an SOP |
| `bulletins.sops.update {id, title, code, category, requireAck}` | Edit an SOP's details |
| `bulletins.sops.release {id, expectedVersion, note}` | Release from the Draft tab after a confirmed save. Under the document lock the server compares the version shown at confirmation (zero for the first release) with the latest release. Returns `version_changed` if someone else released it first and `empty_sop` for an empty draft. |
| `bulletins.sops.acknowledge {id, version}` | A custom callback: records the caller's own acknowledgement after checking `sops.view` on the SOP. Fails with `version_changed` if the version isn't current. |
| `bulletins.sops.acks {id, perPage, pendingPage, ackedPage}` | `{version, members, pending, acknowledged}`, both lists server-paged. Pending is every current member without an acknowledgement of the current version, checked against all acknowledgements. Acknowledged lists everyone who acknowledged, with `member = false` for people who have since left. |
| `bulletins.sops.delete {id}` | Delete an SOP |

Board and SOP record writes validate fields, check `mdt.can` and use the checked `mdt.records.create/update/delete` functions. They record a revision and an audit entry under `bulletins.*` or `sops.*`.

## Board and SOP push events

- `bulletins.changed {id, deleted?}` refreshes current readers of the bulletin.
- `bulletins.sopsChanged {id, deleted?}` refreshes current readers of the SOP.
- `bulletins.sopsAcked {id}` refreshes the acknowledgement tracker for authorised supervisors.

Releasing a version that needs acknowledging notifies online members of the owning department who pass `mdt.can(sops.view)` on that SOP at send time, up to 300. The notification never names the SOP: it says "An SOP needs your acknowledgement" with the version number and a link. A reader who later loses access sees only that generic text; opening the link is checked as usual. Offline members find it under "To acknowledge".

## Exports and integrations

There are no exports. The module uses the MDT foundation and checks live duty through the existing Qbox integration.

## Pages

- **Notices** opens the staff inbox, active management list and archive.
- **Notice** shows the selected version and its personal receipt. Managers also see the tracker and version history.
- **Bulletins** (Department nav): the board, with category chips, search, "Show expired" and New bulletin.
- **Bulletin:** details, pin toggle, delete, tags/access/history (RecordTools), the text in the shared editor (read-only for readers), and backlinks.
- **SOPs** (Department nav): a table with category chips, search, a "To acknowledge" toggle and New SOP.
- **SOP:** loads only SOP metadata, so a reader with `sops.view` alone opens it.
  - The acknowledgement bar.
  - The current version, rendered server-side.
  - The Draft (editors), with the details form and the shared editor.
  - Versions, server-paged, to read any earlier release.
  - Acknowledgements (`sops.acks`), both lists server-paged.
  - Release with a note. Before releasing, the page sends the edits its open editor has not delivered yet.
  - Delete.

## Known limits

- Board and SOP category keys are defined in `server.lua`.
- Bulletin posts expire at the end of the selected local day. Notices use a date and time.
- Pending acknowledgements count the owning department's current members. People who leave drop off the pending list but stay in the acknowledged list, marked as left.
