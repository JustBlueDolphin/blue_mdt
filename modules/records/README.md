# Records

Incident reports, cases and evidence for Watch MDT. Server code lives in `modules/records/` and pages in `web/src/modules/records/`.

- **Reports** cover the narrative, people, charges per suspect, evidence, tags, restrictions and seals. The [owning department determines the workflow](#report-workflow).
- **Cases**: group reports, with a lead and assigned officers, priority, status, photo attachments and a summary doc.
- **Evidence**: type, serial, location, photos, notes, links to reports and cases, and an append-only chain of custody
  across officers, lockers, release to a person and destruction.

All access goes through the foundation: `mdt.can` with the record, `mdt.sqlFilter` on every list,
`mdt.records.create/update/delete` for every write (envelope and domain rows in one transaction), and a revision
plus audit entry per change. Restriction, sealing and tags use the core `records.access`, `records.setAccess` and
`records.setTags` callbacks through `RecordTools`.

## Report workflow

The report’s **owning department** sets the workflow, even when a colleague reads it through sharing. Status never changes public visibility. The existing record access list (ACL), sharing rules, category limits and seals apply at every stage.

### Reports from Dispatch

Open a call and choose **Start report**. Other officers with access can select **Open report** to work on the same incident. If a department has restricted that report, ask the department for access. The call never grants access on its own.

The first author and visible responders appear under **People**. Reopening the linked report or refreshing its active tab adds newly attached, visible responders when you can edit an internal draft. The 40-person limit still applies. Previously attached responders stay on the report. Published, restricted and sealed reports keep their existing people.

**Dispatch updates** shows the latest 100 entries, newest first, while you have both call and report access. Open calls refresh every ten seconds while the tab is active. Closed calls use the archived log. Updates remain in Dispatch and never replace or append to the narrative.

Server administrators can turn off report links with `dispatchIntegration.reports`, disable the timeline with `syncUpdates`, or restore one report per author with `shareReports = false` in `config/server.lua`. With sharing enabled, calls that already have several reports reopen the oldest surviving report. All other reports keep their original numbers, access and history.

### Police reports

A new police report is a **Draft**. Authorised staff can already find and read it. Editors with `reports.edit` can change either stage without approval.

| Action | Result |
| --- | --- |
| **Save draft** | Save the current details and narrative. The report stays **Draft**. |
| **Publish** | Save the work and mark it **Published**. The audience stays the same. |
| **Save changes** | Update a published report and keep it **Published**. |
| **Revert to draft** | Mark the report unfinished again. This keeps the current content. |

Only a **Draft** can be deleted, and the user needs `reports.delete`. Public release uses **MDT tools → Access** and the separate `reports.publish` permission.

Older police reports marked **Awaiting approval** (`submitted`) or **Returned** appear as **Draft**. **Approved** appears as **Published**. This interpretation preserves the original review data and excludes police reports from approval queues.

### Non-police reports

| Action | Result | Required permission |
| --- | --- | --- |
| **Submit** | Send a draft or returned report for review. | `reports.edit` |
| **Approve** | Approve another author’s submission. Nobody can approve their own report. | `reports.approve` |
| **Return** | Send a submission back for corrections. | `reports.approve` |
| **Reopen** | Move an approved report back to draft for editing or deletion. | `reports.approve` |

Submitted and approved content stays locked for everyone, including super-admins. The lock covers details, people, charges, narrative and evidence links. Tags, access, sealing and case membership have separate checks. **Review next** opens another eligible submission by a different author.

## Permissions

In **Department → Permissions**, select **Records**. The table shows initial direct grants for fresh departments. Check the [saved rules and Everyone](../management/README.md#management-and-permissions) on an existing server. Explicit denials win.

| Permission | Initial role | What it allows |
| --- | --- | --- |
| `reports.view` | Police and DOJ base roles | List and read accessible reports, including police drafts |
| `reports.create` | Police base | Start a report |
| `reports.edit` | Police base | Edit unlocked content, publish or revert a police report, or submit a non-police report |
| `reports.approve` | None | Approve, return or reopen non-police reports without needing `reports.edit` |
| `reports.delete` | Police Command | Delete a police draft or a non-police report that is not approved |
| `reports.access` | Police Supervisor | Manage report access |
| `reports.seal` | Police Command | Read, seal and unseal protected reports |
| `reports.publish` | None | Authorise public visibility in access settings, separately from **Publish** |
| `cases.view` | Police and DOJ base roles | List and read accessible cases |
| `cases.create` / `cases.edit` | Police Supervisor | Open or change cases, officers, linked reports and attachments |
| `cases.delete` | Police Command | Delete a case |
| `evidence.view` | Police and DOJ base roles | List and read evidence |
| `evidence.create` / `evidence.edit` | Police base | Log or update evidence |
| `evidence.transfer` | Police base | Record custody changes without needing `evidence.edit` |
| `evidence.delete` | Police Command | Delete incorrect entries while retaining custody history |
| `cases.access` / `evidence.access` | Police Supervisor | Manage case or evidence access |
| `cases.seal` / `evidence.seal` | Police Command | Read, seal or unseal protected cases or evidence |
| `cases.publish` / `evidence.publish` | None | Authorise public visibility |
| `evidence.lockers` | Police Command | Manage department evidence lockers |
| `report_templates.view` | Police and DOJ base roles | Use report templates |
| `report_templates.create` / `report_templates.edit` | Police Command, DOJ Supervisor | Create and edit department wording. The first save needs both. |

Rules beyond the foundation's:

- Only suspects carry charges. Removing a suspect removes their charges.
- Linking evidence to a report or case requires:
  - read access to both sides;
  - edit rights on at least one side.
- Linking a report into a case needs `cases.edit` on the case and `reports.view` on the report.
- Changing tags needs `.edit`, `.access`, and `.seal` while sealed, as core `records.setTags` decides. Each `get` returns this as `can.tags` for the tag picker.

## Field work

- Start a report from a citizen and select witness, victim or suspect. Starting from a registered vehicle
  records the plate, model and verified registration. An unknown or scratched VIN is refused.
  A later plate change keeps the original vehicle link. Owner and warrant details reflect the current registration.
  For older reports and unverified plates, select the recorded plate to check today's registration separately.
- If a colleague changes people or charges while you edit, the MDT refreshes both lists.
  Review the new version and repeat the intended change. Reports linked to warrants must be retained.
- **My location** fills the street when available. **Traffic stop** tries the street and the car ahead.
  A failed lookup still leaves a draft that can be completed by hand.
- If the tab bar is full, close a tab and press **Traffic stop** again to reopen the saved draft.
  Officers with `vehicle.view` can search Reports by the plate recorded at the stop, even after renaming the report.
  **Replace with car in front** asks for confirmation before replacing that vehicle.
- Details on reports, cases and evidence save when leaving a text field or changing a selection. A retry
  is available after a failed write. Other editors' changes to untouched fields are retained.
- If **Save draft** or **Save changes** is disabled, open **Narrative** and wait for the editor and any pending links or edits to finish.
- **File with the court** prepares a draft with the report or case number and up to 20 parties and 20
  links. Suspects become defendants. Witnesses and officers carry over. Victims are left out. Verify the
  suggested parties, links and title before filing.

## Workflow checks

- `common.reportState` resolves the owning department and legacy status. The list, filters and dashboard use the same interpretation.
- `common.reportContent` checks the current stage under the record lock for content writes, evidence links and the shared narrative. A submitted or approved non-police report blocks deletion of linked evidence (`linked_frozen_report`).
- `records.reports.stage` rechecks the police owner, expected status and editor’s access. An ordinary save leaves the stage unchanged. If another editor changed it, reload before retrying.
- Non-police submission and review use `mdt.docs.lock`. The server saves accepted edits and rechecks open editors before releasing the lock.

## Record types

| Type | Prefix | Icon | Colour | Route | Search |
| --- | --- | --- | --- | --- | --- |
| `report` | `#` | file | `#ffa94d` | `report` / `id` | number, title |
| `case` | `#` | folder | `#b197fc` | `case` / `id` | number, title |
| `evidence` | `#` | box | `#69db7c` | `evidence_item` / `id` | number, title, serial |

`dispatch_call` lets text name a call. Only calls the officer may see on the board can be picked, and the chip shows the number only.

Reference search is filtered by `mdt.sqlFilter` in SQL, so `#` chips never list a record the viewer cannot read.

## Doc types

| Doc | Record | View | Edit |
| --- | --- | --- | --- |
| `report.body` | report | `reports.view` | `reports.edit` and an editable stage. Police use Draft or Published. Other departments use Draft or Returned. |
| `case.summary` | case | `cases.view` | `cases.edit` |
| `evidence.notes` | evidence | `evidence.view` | `evidence.edit` |

Upload purposes: `case.attachment` (`cases.edit`) and `evidence.photo` (`evidence.edit`).

## Callbacks

Every callback takes and returns plain tables. Errors are codes, listed under the tables below. Read callbacks declare `read = true`.

| Callback | Permission | Notes |
| --- | --- | --- |
| `records.reports.list` | `reports.view` | `page, perPage, query, status, kind, mine, person, tag, reviewable`. Reviewable limits results to eligible non-police submissions. Up to four suspects per row. |
| `records.reports.get` | `reports.view` | Report, owner workflow (`direct` for police), bookings, people, charges, readable evidence and cases, `penalCode`, `can = { edit, publish, draft, submit, approve, return, reopen, delete, tags }` |
| `records.here` | `reports.view` | Returns the current street or `no_location` |
| `records.reports.create` | `reports.create` | `title, kind, location, occurred, visibility, department?, subject?`. A person or vehicle subject requires edit and read access → `{ id }`. With `call` the server fills title, street, time, units and vehicle from Dispatch and reuses the call’s report by default. |
| `records.reports.dispatch` | `reports.view` | `id` identifies the report. Checks report and call access, adds visible responders to an eligible draft with edit rights and returns the linked updates. |
| `records.dispatch.get` | `reports.view` | `id` → the call for the form. Only on duty, for calls of the officer's service or their own |
| `records.nearby` | `reports.edit` | `id` of the report → `people` within 10 m and `officers` (the officer and whoever sits in the same car). Positions come from the server |
| `records.reports.front` | `reports.edit` | Puts the plate of the car in front (15 m) on the report. Also needs `vehicle.view` |
| `records.reports.last` | `reports.create` | Title, kind and location of the officer's own last report. Never one that is restricted, sealed, tagged or made from a call, and never people, charges or text |
| `records.templates` / `records.saveTemplate` | `report_templates.view` / `.edit` | The department's wording per report kind; saving needs the `version` that was read |
| `records.reports.update` | `reports.edit` | Title, kind, location, occurred |
| `records.reports.people` | `reports.edit` | Send `listVersion` from the report and up to 40 `{ citizenid, role }` entries. Civilians also need `people.view`. |
| `records.reports.charges` | `reports.edit` | Send the same shared `listVersion` and up to 60 `{ id?, citizenid, chargeId, count }` entries. Reload after either edit or a `report_conflict` response. |
| `records.reports.stage` | `reports.edit` | Police only. Send `{ id, status }` with `published` or `draft` to change stage. Returns the new status. |
| `records.reports.submit` | `reports.edit` | Non-police only. Draft or returned → submitted. |
| `records.reports.review` | `reports.approve` | Non-police only. Send `decision` (`approve`, `return` or `reopen`) and `note`. Notifies the author. |
| `records.reports.delete` | `reports.delete` | Police drafts only. Reopen an approved non-police report first. |
| `records.charges.search` | `reports.view` | Current penal code charges, `query`, or `favourites` = up to 12 charge ids for the officer's own quick list |
| `records.cases.list` | `cases.view` | `page, perPage, query, status, priority, mine`; closed cases hidden unless asked |
| `records.cases.get` | `cases.view` | Case plus readable reports, evidence, officers, attachments, `can = { edit, delete, tags }` |
| `records.cases.create` | `cases.create` | The creator becomes lead |
| `records.cases.update` | `cases.edit` | Title, status, priority; sets `closed_at` |
| `records.cases.officers` | `cases.edit` | Up to 25, one lead, members only |
| `records.cases.link` | `cases.edit` | `reportId, linked`; up to 200 reports |
| `records.cases.attach` / `records.cases.detach` | `cases.edit` | Checked image URLs, up to 30 |
| `records.cases.delete` | `cases.delete` | |
| `records.evidence.list` | `evidence.view` | `page, perPage, query, kind, status, mine, locker` |
| `records.evidence.get` | `evidence.view` | Item plus photos, the newest 50 custody steps (oldest first) with `custodyMore` and `custodyTotal`, reports, cases, `can = { edit, transfer, delete, tags }` |
| `records.evidence.custody` | `evidence.view` | `id, before` (the lowest step id shown) → `{ rows, more }`: the 50 steps before it |
| `records.evidence.create` | `evidence.create` | First holder: the officer or a locker; optional `link = { type, id }` |
| `records.evidence.update` | `evidence.edit` | Title, kind, serial, location, collected |
| `records.evidence.addPhoto` / `records.evidence.removePhoto` | `evidence.edit` | Up to 24 photos |
| `records.evidence.transfer` | `evidence.transfer` | `action = transfer, release, destroy`, `to`, `reason` (3+ chars) |
| `records.evidence.link` | `evidence.view` | `type = report, case`, `recordId`, `linked`; edit checked per side |
| `records.evidence.delete` | `evidence.delete` | Custody rows are kept |
| `records.lockers.list` | `evidence.view` | `all?` → `{ rows, manage, departments }` |
| `records.lockers.save` | `evidence.lockers` | In the locker's department; shared lockers are super-admin only |

Module error codes:

- **Requests:** `bad_request`, `bad_title`, `bad_status`, `bad_url`, `too_many`, `reason_required`.
- **People:** `unknown_person`, `not_a_suspect`, `one_lead`.
- **Penal code:** `penal_code_unavailable`, `charge_unavailable`.
- **Workflow:** `report_locked`, `linked_frozen_report`, `own_report`, `evidence_closed`, `same_holder`, `unknown_locker`, `id_unavailable`.

Foundation codes such as `no_permission`, `restricted` and `not_found` pass through. `web/src/modules/records/common.js` (`recordError`) maps all of them to text.

## Concurrency

- Every write holds the record's lock (`mdt.records.lock`), the same lock that checked mutations, `setAccess`, tag changes and `docs.lock` take. The module has no lock of its own.
- Writes that span records hold every record involved through the commit, with `mdt.records.lockMany` (sorted order, never nested inside a single `records.lock`):
  - an evidence link, unlink or create-with-link locks the evidence and the report or case. A report’s stage or seal can change only after the link is saved.
  - a case link: the case and the report;
  - an evidence delete: the evidence and every report it is linked to. Links only change under the evidence lock, so the set read under the locks is final. A link added between the first read and the locks costs one more pass (at most three, then `stale`).
- Because every link path locks the evidence, the 50-links-per-item cap is counted under that lock and cannot be passed by writers editing different sides.
- After the last preparatory await, the checked mutation's `check` rechecks, under that lock:
  - the content guard;
  - module permissions on the live actor (`people.view` for civilians);
  - the other side of a link (both envelopes readable, and the report still open).
  The core then rechecks the action permission, deny and seal before the transaction.
- Locker saves are not record writes. They hold `mdt.records.lock('evidence_locker', id)` and recheck the live actor and its `evidence.lockers` grants after the read, with nothing yielding before the write.

## Push events

- `records.changed { type, id }` goes only to open MDTs whose viewer may read that record. It is checked per viewer against the record's envelope.
- For a deletion, the recipients are worked out before the delete, from the envelope that still exists at that point. Open pages throttle the push and reload.

## Dashboard

- `reports.week` compares the last seven days with the preceding seven. Its hint counts visible police drafts and eligible non-police submissions awaiting the viewer’s approval. Unfinished work can predate this week.

## Exports

None.

## Integrations

- **Legislation module** (`blue_mdt_legislation_charges`, owned by module F):
  - Read only when `mdt.loaded('legislation')`, and only inside `pcall`.
  - Only current charges count: `effective_at <= NOW() AND (repealed_at IS NULL OR repealed_at > NOW())`.
  - A charge is stored as its id plus a copy of code, title, class, fine, jail and points. Later penal code edits never change a filed report.
  - Removing a charge and adding it again replaces the copy with the current law. This counts as a change even when the code and count match, and the history shows the old and new values.
  - Without it, reports work and charges show "penal code unavailable".
- **blue_dispatch** provides `GetCall`, `GetCallUpdates`, `OnDuty` and its assignment table. Without it, reports are written by hand.
- **Street names**: only a game knows them, so the server sends the position to the officer's own game (`blue_mdt:records.street`, `client.lua`) and waits 1.5 seconds. Without an answer the coordinates stay. The name is a label, nothing is decided with it.
- **Foundation upload helper** for case attachments and evidence photos.
- **Foundation notify** for review results, protected by the `report.body` doc so a reader who loses access cannot open it.
- No other resources. Nothing is listed in `dependencies`.

## Tables

Created by `sql/001.sql`:

- **Reports:** `blue_mdt_reports`, `blue_mdt_reports_people`, `blue_mdt_reports_charges`.
- **Cases:** `blue_mdt_cases`, `blue_mdt_cases_reports`, `blue_mdt_cases_officers`, `blue_mdt_cases_attachments`.
- **Evidence:** `blue_mdt_evidence_lockers` (seeded with Mission Row's evidence room), `blue_mdt_evidence`, `blue_mdt_evidence_photos`, `blue_mdt_evidence_custody`, `blue_mdt_evidence_links`.

`sql/002.sql` replaces the date-only list indexes with ones that cover the whole sort:

- reports: `(created_at, number)`, `(status, created_at, number)` and `(kind, created_at, number)`;
- cases: `(updated_at, number)`, `(status, …)` and `(priority, …)`;
- evidence: `(updated_at, number)`, `(status, …)` and `(kind, …)`.

`sql/003.sql` adds the dispatch call and the vehicle to reports, `sql/004.sql` the table `blue_mdt_report_templates`.

`sql/005.sql` adds the participant list version and vehicle record link. `sql/006.sql` adds a nullable unique call key for new shared reports. Older rows remain unchanged.

The names use reports, cases and evidence rather than `blue_mdt_records_*`, so they never read like the core `blue_mdt_records` envelope table. Rows on a page get their people, leads and counts from one batched query each, with no N+1 queries.

The custody table is append-only. The module only ever INSERTs into it, and the test fails on any other statement against it. The detail page shows the newest steps first and reaches older ones by cursor. Recording custody is never capped.

## Known limits

- `sql/002.sql` has not been checked with `EXPLAIN` on representative data. That needs populated tables, and this round ran no database writes.
- Locker capacity and shelf positions are not tracked. A locker is a name and a location.
- Reports cannot be duplicated or merged.
- A case's reports are linked one at a time.
- Evidence once released or destroyed takes no further custody steps.
- Check actual department sharing, categories, seals and roles in FiveM before rollout.

Made with AI.
