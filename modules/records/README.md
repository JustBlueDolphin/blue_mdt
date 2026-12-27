# Records

Incident reports, cases and evidence for blue_mdt. Module folder `records`; pages in `web/src/modules/records/`.

- **Reports**: rich text body, suspects / victims / witnesses / officers, charges per suspect copied from the penal
  code, linked evidence, tags, restriction and sealing, and a draft → submitted → approved / returned workflow.
- **Cases**: group reports, with a lead and assigned officers, priority, status, photo attachments and a summary doc.
- **Evidence**: type, serial, location, photos, notes, links to reports and cases, and an append-only chain of custody
  across officers, lockers, release to a person and destruction.

All access goes through the foundation: `mdt.can` with the record, `mdt.sqlFilter` on every list,
`mdt.records.create/update/delete` for every write (envelope and domain rows in one transaction), and a revision
plus audit entry per change. Restriction, sealing and tags use the core `records.access`, `records.setAccess` and
`records.setTags` callbacks through `RecordTools`.

## Permissions

Category **Records**. Defaults are `{ department type = minimum rank }`; department admin roles hold all of them.

| Permission | Default | What it allows |
| --- | --- | --- |
| `reports.view` | police 0, doj 0 | List and read reports |
| `reports.create` | police 0 | Write new reports |
| `reports.edit` | police 0 | Edit a draft or returned report: fields, narrative, people, charges, evidence links; submit it |
| `reports.approve` | police 2 | Approve, return and reopen. Checked as the `approve` action, so it does not need `reports.edit` |
| `reports.delete` | police 3 | Delete reports that are not approved |
| `reports.access` | police 2 | Change who can read a report |
| `reports.seal` | police 3 | Read and seal sealed reports |
| `reports.publish` | none | Make a report readable by other departments |
| `cases.view` | police 0, doj 0 | List and read cases |
| `cases.create` | police 1 | Open cases |
| `cases.edit` | police 1 | Edit cases, officers, linked reports and attachments |
| `cases.delete` | police 3 | Delete cases |
| `cases.access` / `cases.seal` / `cases.publish` | 2 / 3 / none | As for reports |
| `evidence.view` | police 0, doj 0 | List and read evidence |
| `evidence.create` | police 0 | Log evidence |
| `evidence.edit` | police 0 | Edit details, photos and links |
| `evidence.transfer` | police 0 | Add custody steps (transfer, release, destroy). Checked as the `transfer` action, so it does not need `evidence.edit` |
| `evidence.delete` | police 3 | Delete entries logged by mistake (the custody log stays) |
| `evidence.access` / `evidence.seal` / `evidence.publish` | 2 / 3 / none | As for reports |
| `evidence.lockers` | police 3 | Manage the department's evidence lockers |
| `report_templates.view` | police 0, doj 0 | Use the report templates |
| `report_templates.create` / `report_templates.edit` | police 3, doj 1 | Change a template's wording for the first time / again |

Rules beyond the foundation's:

- Only suspects carry charges. Removing a suspect removes their charges.
- Linking evidence to a report or case requires:
  - read access to both sides;
  - edit rights on at least one side.
- Linking a report into a case needs `cases.edit` on the case and `reports.view` on the report.
- Changing tags needs `.edit`, `.access`, and `.seal` while sealed, as core `records.setTags` decides. Each `get` returns this as `can.tags` for the tag picker.

## Field work

- Start a report from a citizen and select witness, victim or suspect. Starting from a registered vehicle
  records the plate and model after a server lookup. An unknown or scratched VIN is refused.
- **My location** fills the street when available. **Traffic stop** tries the street and the car ahead.
  A failed lookup still leaves a draft that can be completed by hand.
- If the tab bar is full, close a tab and press **Traffic stop** again to reopen the saved draft.
  Officers with `vehicle.view` can search Reports by the plate recorded at the stop, even after renaming the report.
  **Replace with car in front** asks for confirmation before replacing that vehicle.
- Details on reports, cases and evidence save when leaving a text field or changing a selection. A retry
  is available after a failed write. Other editors' changes to untouched fields are retained.
- **Review next** after approval opens another eligible report by a different author.
- **File with the court** prepares a draft with the report or case number and up to 20 parties and 20
  links. Suspects become defendants. Witnesses and officers carry over. Victims are left out. Verify the
  suggested parties, links and title before filing.

## Report workflow and the approval lock

| Step | From | To | Permission | Who |
| --- | --- | --- | --- | --- |
| Submit | draft, returned | submitted | `reports.edit` | Anyone who may edit it |
| Approve | submitted | approved | `reports.approve` (the `approve` action) | Never the author. No exception for super-admins: separation of duties is a workflow rule, not access |
| Return | submitted | returned | `reports.approve` | Any approver, the author included. It works as a withdrawal and approves nothing |
| Reopen | approved | draft | `reports.approve` | Any approver, the author included. The report then needs a fresh approval by someone else |

Reopening sits behind `reports.approve`. It does not get a separate `reports.reopen` permission, because it only ever leads back to an approval by someone else.

**Content is frozen from submit until return or reopen.** The rule is the same for everyone, approvers and super-admins included. Content means:

- title, kind, location and time;
- people;
- charges;
- evidence links on either side, including logging evidence with a link to the report;
- the narrative (`report.body`).

Submitted narratives are frozen too, not left editable by the author until review. The approver then approves exactly the text they read. An author who spots a mistake asks for a return, or returns it themselves if they hold `reports.approve`.

These are not content, and stay changeable on submitted and approved reports:

- tags, access and sealing (core `records.setTags` and `records.setAccess`);
- membership in a case (the link belongs to the case);
- the review fields of the status steps themselves.

An approved report must be reopened before it can be deleted.

How it is enforced:

- One guard, `common.reportContent(id)`, reads the live status. Every content write runs it inside the checked mutation's `check`, under the report's record lock, after the last preparatory await. The evidence side runs it for links and for create-with-link, holding the report's lock too (see Concurrency).
- Evidence linked to a submitted or approved report cannot be deleted (`linked_frozen_report`): that would take an exhibit off frozen content. Its custody rows are never deleted anyway.
- The narrative's `canEdit` is the same guard. The server therefore refuses joins as editor, updates and Ctrl+S once a report is submitted or approved.
- Submit, approve, return and reopen run inside `mdt.docs.lock`. Edits the room already accepted are saved before the status changes. An edit in flight finishes first. Edits that arrive meanwhile wait, then are refused. Open editors turn read only before the lock is released, and reopening gives them their edit right back.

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
| `report.body` | report | `reports.view` | `reports.edit`, and `canEdit`: draft or returned only |
| `case.summary` | case | `cases.view` | `cases.edit` |
| `evidence.notes` | evidence | `evidence.view` | `evidence.edit` |

Upload purposes: `case.attachment` (`cases.edit`) and `evidence.photo` (`evidence.edit`).

## Callbacks

Every callback takes and returns plain tables. Errors are codes, listed under the tables below. Read callbacks declare `read = true`.

| Callback | Permission | Notes |
| --- | --- | --- |
| `records.reports.list` | `reports.view` | `page, perPage, query, status, kind, mine, person, reviewable`. Reviewable filters for eligible submitted reports. Rows include up to 4 suspects |
| `records.reports.get` | `reports.view` | Report plus `bookings` (what was booked per suspect), people, charges, readable evidence and cases, `penalCode`, `can = { edit, submit, approve, return, reopen, delete, tags }` |
| `records.here` | `reports.view` | Returns the current street or `no_location` |
| `records.reports.create` | `reports.create` | `title, kind, location, occurred, visibility, department?, subject?`. A person or vehicle subject requires edit and read access → `{ id }`. With `call` the server fills title, street, time, units and vehicle from dispatch; one report per call and author, asking again returns the same one |
| `records.dispatch.get` | `reports.view` | `id` → the call for the form. Only on duty, for calls of the officer's service or their own |
| `records.nearby` | `reports.edit` | `id` of the report → `people` within 10 m and `officers` (the officer and whoever sits in the same car). Positions come from the server |
| `records.reports.front` | `reports.edit` | Puts the plate of the car in front (15 m) on the report. Also needs `vehicle.view` |
| `records.reports.last` | `reports.create` | Title, kind and location of the officer's own last report. Never one that is restricted, sealed, tagged or made from a call, and never people, charges or text |
| `records.templates` / `records.saveTemplate` | `report_templates.view` / `.edit` | The department's wording per report kind; saving needs the `version` that was read |
| `records.reports.update` | `reports.edit` | Title, kind, location, occurred |
| `records.reports.people` | `reports.edit` | Up to 40 `{ citizenid, role }`; civilians also need `people.view` |
| `records.reports.charges` | `reports.edit` | Up to 60 `{ id? , citizenid, chargeId, count }`; kept rows keep their copy, new rows copy the current law |
| `records.reports.submit` | `reports.edit` | Draft or returned → submitted |
| `records.reports.review` | `reports.approve` | `decision = approve, return, reopen`, `note`; notifies the author |
| `records.reports.delete` | `reports.delete` | Not while approved |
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
  - an evidence link or unlink, from either side, and create-with-link: the evidence and the report or case. The new evidence's id is locked before its envelope exists. A report cannot be submitted, approved or resealed until the link has landed;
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

- `reports.week`: reports created in the last 7 days against the 7 before, under the viewer's policy, as `{ value, previous, hint }`. Viewers with `reports.approve` also see the pending-approval count in `hint`.

## Exports

None.

## Integrations

- **Legislation module** (`blue_mdt_legislation_charges`, owned by module F):
  - Read only when `mdt.loaded('legislation')`, and only inside `pcall`.
  - Only current charges count: `effective_at <= NOW() AND (repealed_at IS NULL OR repealed_at > NOW())`.
  - A charge is stored as its id plus a copy of code, title, class, fine, jail and points. Later penal code edits never change a filed report.
  - Removing a charge and adding it again replaces the copy with the current law. This counts as a change even when the code and count match, and the history shows the old and new values.
  - Without it, reports work and charges show "penal code unavailable".
- **blue_dispatch**: `GetCall`, `OnDuty` and its unit table, read on the server (`dispatch.lua`). Without it, reports are written by hand.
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

The names use reports, cases and evidence rather than `blue_mdt_records_*`, so they never read like the core `blue_mdt_records` envelope table. Rows on a page get their people, leads and counts from one batched query each, with no N+1 queries.

The custody table is append-only. The module only ever INSERTs into it, and the test fails on any other statement against it. The detail page shows the newest steps first and reaches older ones by cursor. Recording custody is never capped.

## Known limits

- `sql/002.sql` has not been checked with `EXPLAIN` on representative data. That needs populated tables, and this round ran no database writes.
- Locker capacity and shelf positions are not tracked. A locker is a name and a location.
- Reports cannot be duplicated or merged.
- A case's reports are linked one at a time.
- Evidence once released or destroyed takes no further custody steps.

Made with AI.
