# Courts

Court documents, the court calendar and the public docket for blue_mdt. Module folder `courts`; pages in
`web/src/modules/courts/`. Works with the `legislation` module (module F); either can run alone.

- **Court documents**: complaints, charging documents, motions, subpoenas, warrants, orders, rulings, verdicts,
  sentences and other filings. Each has rich text in the shared editor (`courts.body`), a case number, parties
  (defendant, plaintiff, prosecutor, defense attorney, judge, officer, witness, chosen by citizen id with names
  looked up on the server), linked `#` records, image attachments (≤ 10), a status and a visibility (internal,
  public, restricted or sealed, set through the shared access panel).
- **Filing and decisions.** The MDT opens a draft first. Details save as they change. Filing waits for
  pending text edits and notifies the parties. Use Access to publish a filed document when authorised.
  Before returning a public filing to Draft, use **MDT tools → Access** and choose a non-public visibility.
  A draft cannot be published. Older drafts still marked Public stay hidden from the portal until someone
  changes their visibility, files them and deliberately publishes them again.
  The Court panel on a report or case finds visible filings by their direct link or the default case
  number, so a document remains reachable after a court renumbers it.
  For a non-judicial filing in filed or pending status, a DOJ judge with `court.rule` and read access
  can grant it or deny it with a reason, including across departments. The author cannot decide it.
  A decision records the judge, time and note. General edits cannot grant or deny a filing.
- **Judicial filings.** Warrants, orders, rulings, verdicts and sentences require `court.rule`. The same
  applies to reopening a filing as a draft and writing judicial or post-draft text in the owning department.
- **Sentencing.** From a defendant on a filing or hearing, open the linked sentence or choose a linked
  report with charges. Recording a sentence and adding its link are separate permission checks. If the
  second fails, the sentence remains recorded and a document editor can link it.
- **Scheduling.** A hearing can inherit the case and parties. The form proposes the current judge where
  permitted. Use Save changes to reschedule. Each attendance selection is recorded separately.
  Parties receive notices when the hearing moves to another courtroom, changes time, is cancelled
  or returns to Scheduled. A restricted filing starts with a restricted docket. For a sealed source,
  the form defaults to Sealed when available and otherwise warns the scheduler to review visibility.
  A departing party receives a cancellation for the original appointment without a link or new location.
  A civilian can open **/law docket** for their own unread notices, including those sent while offline.
  This inbox covers notices created after the update. Older reminders remain in the staff inbox.
  Mark a notice read to clear it and show older ones. The personal list contains only the hearing time,
  courtroom and change. It does not grant access to the case.
- **Warrants**: a warrant document can point to module A's `#warrant` record (`warrant_id`). There is no warrant
  table here.
- **Named readers**: prosecutors, defense attorneys, judges and officers named as parties become named readers of
  the document's ACL (defendants and witnesses never do). The readers follow the parties: a party who leaves, or
  moves to a role that does not read, is removed in the same locked step (that needs `court.access`, else the
  change is refused). Only what the party role added leaves: `blue_mdt_courts_party_acl` (`sql/003.sql`) records
  who a party role added, and a reader also granted through Access first or through discovery keeps that grant.
  Filing in a case also gives the case owner's department read access.
- **Lawyers** (primary department of type `lawyer`) see only the cases they are currently on: their filings are
  `restricted` to the named readers (never the whole Defense department), and they file under a document or into
  an existing case number only as a reader-role party of it.
- **Discovery**: the owning department (`court.request` on the document) or a reader-role party of it holding
  `court.request` asks for records linked to the document. `court.discovery` on the document (its owning
  department), not the requester, approves or denies. Approving adds the requester as a read-only named reader of
  each record the approver may see (`.view`) and share (`.access`, plus `.seal` when sealed), checked under that
  record's lock. A party's request is shared only while they are still on the case. The result per record is kept.
- **Calendar**: hearings and trials with a date, time, length, courtroom, judge and parties. Every party is
  notified when it is scheduled, moved or cancelled, and reminded 30 minutes before. Attendance per party
  (attended, missed, excused). The "Missed" view lists hearings marked missed or with a party who missed. The
  week view steps by local calendar days and shows the browser's time zone. Notifications and record chips give
  hearing times in UTC, labelled `UTC` (a stored notification text cannot follow each reader's zone).
- **Portal**: the public docket (public hearings, two weeks at a time) and public court records (text through
  `docs.public`, party names and roles only, links filtered to public records). In the civilian portal (`/law`).
  The `court-doc` and `hearing` pages open in both modes: the MDT view for those with `court.view` /
  `hearings.view`, the public view (`PortalDoc`, `PortalHearing`) in the portal and for everyone else, so public
  chips and docket rows open where the viewer is.

## Permissions

These are the initial direct grants in fresh departments. Check the saved rules, **Everyone** and any explicit denials under **Department → Permissions → Courts**. A court document’s public release is separate from the status of any [linked report](../records/README.md#report-workflow).

| Permission | Initial role | What it allows |
| --- | --- | --- |
| `court.view` | Police, DOJ and legal defence base roles | Read accessible court documents, including those naming you |
| `court.create` | Police Supervisor, DOJ and legal defence base roles | File non-judicial documents |
| `court.edit` | Police Supervisor, DOJ and legal defence base roles | Edit your department’s documents |
| `court.rule` | DOJ Supervisor | File judicial documents, decide eligible filings and issue orders |
| `court.delete` | DOJ Supervisor | Delete your department’s documents |
| `court.access` | Police Supervisor, DOJ and legal defence base roles | Manage access and name readers when filing |
| `court.seal` | DOJ Supervisor | File, read and seal protected documents |
| `court.publish` | DOJ Supervisor | Make a document public on the portal |
| `court.request` | DOJ and legal defence base roles | Request discovery |
| `court.discovery` | Police and DOJ Supervisor | Decide discovery requests |
| `hearings.view` | Police, DOJ and legal defence base roles | Read the calendar |
| `hearings.create` / `hearings.edit` | DOJ base | Schedule, move or cancel hearings and record attendance |
| `hearings.delete` / `hearings.seal` | DOJ Supervisor | Delete or seal hearings |
| `hearings.access` / `hearings.publish` | DOJ base | Manage hearing access or publish to the public docket |

Upload purpose `court.attachment` (needs `court.create`).

## Record types

| Type | Prefix | Permission | Page |
| --- | --- | --- | --- |
| `court_doc` | `#` | `court` | `court-doc` (MDT and portal) |
| `hearing` | `#` | `hearings` | `hearing` (MDT and portal) |

Doc type: `courts.body` (record `court_doc`, view `court.view`, edit `court.edit`, `canEdit`: drafts of
non-judicial kinds, otherwise `court.rule` on the document; public: readable through `docs.public` when the
document is public).

## Callbacks

| Name | Policy | Payload |
| --- | --- | --- |
| `courts.docs` | `court.view` | `{ query, kind, status, caseNo, linkedRecord?, mine, page, perPage }`. Optional `linkedRecord` accepts a readable report or case as `{ type, id }`. |
| `courts.doc` | `court.view` | `{ id }`, returns parties, discovery, related documents, hearings, `can` flags |
| `courts.fileDoc` | `court.create` | `{ kind, title, status?, visibility?, caseNo?, parentId?, warrantId?, parties, links }` |
| `courts.updateDoc` | `court.edit`, plus `court.rule` for judicial changes | `{ id, title?, status?, expectedStatus?, caseNo?, warrantId?, parties?, links?, attachments? }` |
| `courts.decide` | DOJ `court.rule` and read access | `{ id, decision, note? }`, granted or denied. A denial requires a note. See migration 004. |
| `courts.deleteDoc` | `court.delete` | `{ id }` |
| `courts.requestDiscovery` | `court.request` | `{ docId, request, items = [{ type, id }] }` (≤ 5 open per requester) |
| `courts.decideDiscovery` | `court.discovery` | `{ id, approve, note? }` |
| `courts.hearings` | `hearings.view` | `{ from, to }` (≤ 42 days, whole range) or `{ query, status ('missed'), mine, page }` |
| `courts.hearing` | `hearings.view` | `{ id }` |
| `courts.scheduleHearing` | `hearings.create` | `{ kind, title, startsAt, duration, courtroom, judge, caseNo?, docId?, visibility, parties }` |
| `courts.updateHearing` | `hearings.edit` | `{ id, ...fields }` |
| `courts.attendance` | `hearings.edit` | `{ id, citizenid, role, value = attended\|missed\|excused\|none }` |
| `courts.deleteHearing` | `hearings.delete` | `{ id }` |
| `courts.myNotices` | own character | `{}` returns up to six unread hearing notices with no record links |
| `courts.readNotice` | own character | `{ id }` marks one hearing notice read |
| `courts.publicDocket` | public, read, cost 2 | `{ from, days (1–31), query, page }` |
| `courts.publicDocs` | public, read, cost 2 | `{ query, kind, page }` |
| `courts.publicDoc` | public, read, cost 2 | `{ id }` |
| `courts.publicHearing` | public, read | `{ id }`. One public hearing; its document id only when that is public |

Push events: `courts.changed` `{ id }` (to `court.view` holders) and `hearings.changed` `{ id }` (to
`hearings.view` holders).

## Exports and events

- Filings and new hearings go through the `announce` module (`court.filed`, `hearing.scheduled`), which applies
  each department's choice, sends nothing for sealed records and only the id for restricted ones, and texts
  defendants. The old `blue_mdt:courtFiled` and `blue_mdt:hearingScheduled` events were removed in phase 2.5:
  they named a sealed hearing's parties to any server script. See `modules/announce/README.md`.
- The portal opens with `/law docket` or `/law documents` (client export `OpenLawPortal`, in `legislation`).

## Integrations

- Module A: warrant documents link the `warrant` record type when it is loaded (`mdt.records.type('warrant')`).
- Notifications via `mdt.notify`. Document notices are protected doc references; hearing notices carry only the
  time and courtroom, never the title.

## Known limits

- Hearing reminders run every 60 s. Changing the time or courtroom, or restoring a scheduled hearing,
  resets the reminder. Its marker and the notices commit together. A failed live alert leaves the
  saved notice available on the docket or in the staff inbox.
- A calendar week returns at most 300 hearings.
- Parties: at most 20 per document or hearing. Links: 20. Attachments: 10 images.
- Approving discovery shares only the records the approver may share. The rest are reported per record.
- Party provenance: a person a party role added stays party-derived if someone later re-adds them by hand in
  Access while they are still a party (the panel shows them as already listed). Removing the party removes them;
  re-add them in Access afterwards. Records filed before `sql/003.sql` have no provenance rows, so their party
  readers stay when the party is removed; remove those in Access.
- Hearing times in notifications are UTC (labelled); the calendar shows the browser's zone.
- Portal court pages (public documents, the docket, a public hearing) are snapshots: they refresh when reopened.
- `sql/003.sql` adds `blue_mdt_courts_party_acl` (party reader provenance).
- `sql/002.sql` adds `as_party` to discovery requests (a party's request is shared only while they are a party).

Made with AI.
