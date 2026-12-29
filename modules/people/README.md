# People

Citizen profiles, warrants, immutable charge copies, sentencing, outstanding bank fines and People settings. **Made with AI**. See also [Records](../records/README.md) and [Courts](../courts/README.md).

## Warrants

The dashboard lists up to six recently issued open warrants, including ones from earlier shifts.
**View all** opens the full list. Select a person and confirm **Open warrant** to read the record.
The name and mugshot require access to the citizen. An arrest warrant and a search warrant have separate labels.

On a citizen profile, the **Warrants** panel shows current warrants first, then the rest of the history.
A medical warning released to the viewer appears below **Identity**. BOLOs remain above the columns.

Use **New warrant** on a citizen, in the warrant list or from a report. A search warrant needs a
description of what may be searched. A request needs a reason. The signature starts the validity period.
**My warrants** shows recent requests and decisions. **Warrants to sign** excludes the viewer's own
requests. A refusal needs a reason. The requesting department can withdraw a request or ask again.

Fresh police and DOJ departments grant `warrants.request` to **Supervisor**. It allows requests and service of visible open warrants.
`warrants.create` grants direct issue and allows a different authorised officer in the owning department to
sign. A DOJ holder can decide another department's request with read access. To require judge sign-off for
ordinary police roles, remove their `warrants.create` grants under Management → Permissions and leave
`warrants.request`. Check **Everyone**, the officer’s other roles and department administrator access as well. Migration 005 stores the search scope,
request details, source report and decision.

**Arrest on this warrant** reuses the report that supplied the charges. If those charges have changed,
review the report and warrant before proceeding. For a standalone arrest warrant, the server creates
one report with the suspect and charges, links it and marks the warrant served in one transaction.
After a lost reply or reconnect, reopen the warrant and select **Open arrest report**. Retrying returns
the same report and preserves later edits. A search warrant has no arrest action.

On a filing or hearing, select **Sentence** beside a defendant to see their available reports and
sentences. A sentence linked both directly and through its report appears once. If no choices are
available, use **Record a separate sentence** only for a distinct offence.

## Expungement orders

Open a citizen’s **Arrests and sentences**, choose the sentence and select **Expunge sentence** under **Judicial order**. Enter the order or reason, up to 500 characters. An on-duty member of the primary justice department needs an active job there, `sentences.expunge`, `sentences.view`, `people.view` and access to both records. Expungement has no initial direct grant. As elsewhere, department administrators receive their department’s permissions unless explicitly denied. A police administrator or secondary justice membership alone does not qualify.

The court can act only after the final fine has been paid, waived or reduced to zero, any account deposit has been resolved, and custody has ended. An applied jail term requires a verified zero remaining time in the server’s `xt_prison` record. If the provider or its record is missing, verification fails closed. Zero-term sentences work without the prison provider. An order never applies, forgives or refunds a payment and never releases a person.

The original sentence, charge copies, plea terms, payment and custody history, report, warrant and evidence remain intact. The sentence disappears from normal lists, searches, timelines, report booking links, references and direct access. The same booking cannot generate a second fine or jail term. A report or warrant still follows its own access rules.

Justice administrators with `sentences.expunged` can select **Review expungement orders** on the citizen profile. The newest decision appears first. **Restore sentence** also requires `sentences.restore`, a current order and a new reason. Restoration reinstates the original access rules. Server superadmins can exercise these powers, but nobody can act on their own sentence. The restricted register preserves each order, actor, time, version and reason. The general audit logs the action without the citizen or the reason.

Migration `006.sql` adds the visibility marker, version and append-only register. `people.expunge` and `people.restore` take a sentence ID, current version and reason. `people.expungements` takes a citizen ID and pagination.

## Permissions and records

`people.view` now defaults to police/DOJ only (no EMS). `people.fingerprints` gates both fingerprint fields and fingerprint search. `people.licenses_view`, `people.vehicles` and `people.properties` separately gate those data classes, police/DOJ by default. These custom action names are steward-scoped by the foundation; police/DOJ are the person type's stewards. Licence edits require `people.licenses` plus `people.edit`; editable keys come from module-local `config.lua` (id, driver, weapon by default). All existing licence metadata keys are displayed to authorised viewers. Online and offline edits use guarded qbx SetMetadata; the players table is never updated directly.

Other permissions: `people.access|seal|publish`, `warrants.view|request|create|edit|access|seal|publish`, `sentences.view|create|edit|access|seal|publish`, `sentences.reduce` (integer 0-50), `sentences.collect`, `sentences.jail`, `people.manage` and `people_settings.create|edit`. No unused warrant/sentence delete permissions are registered. Explicit denies, seals, stewards and department ownership remain foundation policy.

Record types: extended core `person` (route only), `warrant`, `sentence`, and `people_settings` (fixed fines singleton). Settings navigation and reads/writes require `people.manage`; checked initialization/save additionally need `people_settings.create`/`people_settings.edit` in the owning department. Grant those together to the manager in Management. The first save establishes the singleton's envelope. No permissions are granted by the UI or by mocks.

Document: `person.notes` with lazy shared Editor and tab owner. Upload purpose: `person.mugshot`. Tags, access, revisions and backlinks use foundation components. Citizenids are masked on warrant/sentence lists and detail when the subject's person envelope is not visible; masking checks batch-load person envelopes on lists.

## Callbacks, events and lists

Every callback starts `people.`. The callbacks include `search`, `profile`, `photo`, `license`, `vehicles`, `properties`, `charges`, `records`, `record`, `issueWarrant`, `requestWarrant`, `decideWarrant`, `resolveWarrant`, `arrestWarrant`, `sentenceOptions`, `sentence`, `collectFine`, `applyJail`, `resetJail`, `reviewFine`, `unsettledDeposits`, `depositBalance`, `resolveDeposit`, `settings`, `saveSettings`, `timeline`. Every read-only callback declares `read = true`. Writes validate fields, use server-resolved citizens and charges, and log revisions/audits. New records, settings, manual review and ordinary edits use checked records.create/update. System effect-state transitions use the F1 module-bound writer described below.

Lists use sqlFilter, server pagination and batched mdt.filter; count and page share their predicate. The profile shows up to the latest 100 outstanding/uncertain sentences the viewer can read, with links to collect/review. Charge lists cap selection at 30 distinct current charges; warrants allow 1-720 hours. Warrant resolves serialize the reread, checked update and revision, so a losing resolve cannot create a false status revision. Expiry is logical in SQL; expired warrants cannot be served. Capability probes and push filters are silent.

Push `people.changed` contains an ID, silently filtered by person access. Dashboard provider `warrants.open` uses sqlFilter. Server-local `QBCore:Server:PlayerLoaded` listens to the live qbx citizenid and source values (never table identity) to collect outstanding fines; it is not a network event. No module exports or client net handlers are added.

## Money, deduplication and jail

ChargeForm generates one UUID per form instance and retains it on errors. Sentence and warrant requests require it. SQL migration 002 adds UNIQUE(request_actor,request_key) to both tables. Same-actor retries return the persisted record and never repeat effects. Production FIFO serialization covers concurrent same-key submits and all payment/jail/review operations for one citizen. Keys do not expire. For report bookings, migration 004 also enforces one sentence per report and suspect across different officers and request keys.

Fines and jail totals are computed from current legislation rows, with a separately authorised maximum 50 percent reduction. Client amounts and alternative citizenids are ignored. Legislation availability uses the facade's mdt.modules list and guarded queries.

A fine starts `outstanding`. Only an online qbx player with matching citizenid and enough bank funds can be charged. No offline balances, cash or inventory are touched; no debit is attempted when funds are short. A persistent compare-and-set claims `outstanding -> charging` before RemoveMoney. There is no yielding call between the final bank balance check and qbx's synchronous debit. Success becomes `paid_bank`; definite refusal returns to outstanding; an export exception becomes `pending_review`. A DB/audit/revision exception may leave charging, which is treated as uncertain. Replies are reconstructed from stored status, including retries. An officer lacking sentences.edit can still complete an authorised payment.

Offline and short-funded fines remain outstanding on the profile. PlayerLoaded or `collectFine` (sentences.collect on the sentence) tries collection with the same claim. Charging/pending_review are NEVER automatically debited again. `reviewFine`, behind sentences.edit and the checked update path, requires a reason and an explicit paid_bank/waived decision after reviewing external evidence; it never debits the citizen. Confirming paid_bank also triggers a pending business deposit; waiving cancels a pending deposit. qbx money logs are logger/webhook output, not a durable SQL receipt table. Never mark a payment paid without verifying it.

Managers choose **Where fines go** in People settings. Each new sentence records the selected destination, including when the citizen is offline. Changing settings or starting a provider later cannot redirect the payment. This uses the existing destination column.

- **Remove money from circulation** is the default. An empty destination means no account receives the fine. Servers that relied on automatic city routing should select **City court collections** for new sentences.
- **City court collections** stores `@city` and sends the paid fine through `blue_city:Collect` using the court split. Check the exact `MDT fine <sentence ID>` reference in the city ledger before resolving a deposit. Older blank receipts with an existing deposit attempt still use this route for review.
- **Business account** stores a job name. The manager needs the business deposit permission for that account. Check its balance and statement before resolving a deposit.

A separate claim guards the destination credit after a successful debit. A missing provider or uncertain outcome leaves the credit in **Unsettled deposits**. Confirm a completed credit, allow one retry only with evidence of a failed credit, or record a reason to cancel. These actions never debit the citizen again.

Officers with `sentences.jail` can apply a term in person. The server uses `SetJailTime(source,total,before)` to add the months to the current term, up to 99999. It retries up to three times if the remaining time changed during the call. A refusal with unchanged time or the requested total requires review. A successful write followed by uncertain transport records `time_set` and cannot replay.

If **Custody review needed** appears, check the prison record and document the outcome on the sentence receipt. Choose **Mark jail time set** if the term was applied. Choose **Allow retry** only if the prison confirms the term was never added. This enables a separate **Apply jail** action in person. Leave uncertain cases unresolved. Review decisions are audited. Expungement requires verified zero remaining time.


## Integrations

All calls to qbx_core, qbx_phone, blue_vin, qbx_properties, xt-prison and blue_business are guarded by GetResourceState and pcall. No dependencies are added. Vehicles use blue_vin SearchRecords with whitelisted fields; properties expose owner registry ID/name only. Phone uses the verified online source and qbx_phone GetPhoneNumber export (checked in server/main.lua and docs/exports.md). Offline citizens show their last used qbx_phone SIM (`qbx_phone_simcards`), then charinfo.phone, visibly labelled possibly outdated. Search matches the stored charinfo phone and, when qbx_phone runs and the query has 3 or more digits, any SIM number whose last user is that citizen (offline too).

## Custody and payment reconciliation

For an interrupted jail handoff, check the custody provider before intervening. Mark time as set only after verifying it. For a failed application, allow a separate retry only when the provider confirms no time was added. Record the evidence and reason. Leave uncertain cases unresolved.

If a deposit is uncertain, check its reference with the receiving account. Missing statements do not establish that a payment failed. Retry only with evidence of a failed credit. Review the saved receipt and record the reason for any manual resolution.

## Custody and notifications

- `people.custody` (the police and DOJ base roles in fresh departments, steward-scoped like the other people.* views): the profile shows prison time left (xt-prison: live `jailTime` state when online, `xt_prison` table when offline; Unknown when xt-prison is stopped) and the qbx_police ankle monitor (`metadata.tracker`). Live location stays with qbx_police's command.
- Properties list key holders (qbx_properties `keyholders`, behind `people.properties`). A holder is named only when the viewer may view that person; others are counted as restricted.
- Warrant issue/resolve and new sentences call the announce bus (`modules/announce`), which applies department choice and visibility. Retried requests announce nothing.

## Booking and overview (25 December 2026)

- **Booking from a report** (`booking.lua`): sentence, fine and warrant take the charges from the report on the server. `sql/004.sql` allows one sentence and one arrest warrant per report and suspect, so a retry or a second officer books nothing twice.
- **Alerts**: `people.profile` returns `alerts` with open warrants and BOLOs, each only for viewers who may read that record.
- **Time line** (`people.timeline`, behind `people.view`, `overview.lua`): reports, warrants, sentences, licence changes and vehicles, newest first, at most 40 of each. Each kind needs its own permission; restricted and sealed records are left out without a hint. Cars that were sold on are not in it.
