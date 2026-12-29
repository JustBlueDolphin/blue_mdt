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

**Arrest on this warrant** adds the suspect and the charges to a new report before marking the warrant
served. If a later step fails, **Open arrest report** reopens that draft during the same MDT session.
Check the charges and warrant status before marking it served manually. A search warrant has no arrest action.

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

Every callback starts `people.`: `search`, `profile`, `photo`, `license`, `vehicles`, `properties`, `charges`, `records`, `record`, `issueWarrant`, `requestWarrant`, `decideWarrant`, `resolveWarrant`, `sentence`, `collectFine`, `applyJail`, `reviewFine`, `unsettledDeposits`, `depositBalance`, `resolveDeposit`, `settings`, `saveSettings`, `timeline`. Every read-only callback declares `read = true`. Writes validate fields, use server-resolved citizens and charges, and log revisions/audits. New records, settings, manual review and ordinary edits use checked records.create/update. System effect-state transitions use the F1 module-bound writer described below.

Lists use sqlFilter, server pagination and batched mdt.filter; count and page share their predicate. The profile shows up to the latest 100 outstanding/uncertain sentences the viewer can read, with links to collect/review. Charge lists cap selection at 30 distinct current charges; warrants allow 1-720 hours. Warrant resolves serialize the reread, checked update and revision, so a losing resolve cannot create a false status revision. Expiry is logical in SQL; expired warrants cannot be served. Capability probes and push filters are silent.

Push `people.changed` contains an ID, silently filtered by person access. Dashboard provider `warrants.open` uses sqlFilter. Server-local `QBCore:Server:PlayerLoaded` listens to the live qbx citizenid and source values (never table identity) to collect outstanding fines; it is not a network event. No module exports or client net handlers are added.

## Money, deduplication and jail

ChargeForm generates one UUID per form instance and retains it on errors. Sentence and warrant requests require it. SQL migration 002 adds UNIQUE(request_actor,request_key) to both tables; same-actor retries return the persisted record and never repeat effects. Production FIFO serialization covers concurrent same-key submits and all payment/jail/review operations for one citizen. Keys do not expire. A different key is an intentionally different sentence.

Fines and jail totals are computed from current legislation rows, with a separately authorised maximum 50 percent reduction. Client amounts and alternative citizenids are ignored. Legislation availability uses the facade's mdt.modules list and guarded queries.

A fine starts `outstanding`. Only an online qbx player with matching citizenid and enough bank funds can be charged. No offline balances, cash or inventory are touched; no debit is attempted when funds are short. A persistent compare-and-set claims `outstanding -> charging` before RemoveMoney. There is no yielding call between the final bank balance check and qbx's synchronous debit. Success becomes `paid_bank`; definite refusal returns to outstanding; an export exception becomes `pending_review`. A DB/audit/revision exception may leave charging, which is treated as uncertain. Replies are reconstructed from stored status, including retries. An officer lacking sentences.edit can still complete an authorised payment.

Offline and short-funded fines remain outstanding on the profile. PlayerLoaded or `collectFine` (sentences.collect on the sentence) tries collection with the same claim. Charging/pending_review are NEVER automatically debited again. `reviewFine`, behind sentences.edit and the checked update path, requires a reason and an explicit paid_bank/waived decision after reviewing external evidence; it never debits the citizen. Confirming paid_bank also triggers a pending business deposit; waiving cancels a pending deposit. qbx money logs are logger/webhook output, not a durable SQL receipt table. Never mark a payment paid without verifying it.

People settings store a fine destination in the DB. Default: **removed (no account)**. An optional blue_business job account is checked with its guarded Can(source,job,'bank.deposit') export at configuration time; only a manager may change it. Each new sentence snapshots its destination. After a successful debit, a separate destination_status claim guards blue_business:AddMoney. deposited confirms success; pending/depositing/pending_review are resolvable from the audited unsettled list if an external call or later write fails. Do not retry a destination deposit blindly: AddMoney is not idempotent. No money is silently redirected to another account after the sentence is created.

xt-prison's on-disk qbx bridge exports SetJailTime(source,months); movement uses lib.callback.await('xt-prison:client:enterJail',source,months). Creation additionally checks sentences.jail before applying time. The adapter verifies source/citizen identity, claims manual_required -> applying, then runs the time/movement calls in a thread so the officer and per-citizen payment queue do not wait for movement. Successful time with uncertain movement is time_set (never replayed); applied_xt confirms movement. A new sentence adds its months to what is left. The time comes from `xt_prison`, never from the player's state bag. It is passed as the third argument, `SetJailTime(source,total,before)`: the prison answers false when the time changed in between (released, `/jail`, a minute served). Then the MDT reads again, three times at most, and falls back to manual_required. A total above 99999 is refused (`jail_limit`). System transitions push people.changed through a silent sentence-access filter.


## Integrations

All calls to qbx_core, qbx_phone, blue_vin, qbx_properties, xt-prison and blue_business are guarded by GetResourceState and pcall. No dependencies are added. Vehicles use blue_vin SearchRecords with whitelisted fields; properties expose owner registry ID/name only. Phone uses the verified online source and qbx_phone GetPhoneNumber export (checked in server/main.lua and docs/exports.md). Offline citizens show their last used qbx_phone SIM (`qbx_phone_simcards`), then charinfo.phone, visibly labelled possibly outdated. Search matches the stored charinfo phone and, when qbx_phone runs and the query has 3 or more digits, any SIM number whose last user is that citizen (offline too).

## Custody and payment reconciliation

For an interrupted jail handoff, check the custody provider before intervening. The jail reset requires a reason and records the time as set. It will never apply a second sentence. Only use separate staff tools if the provider confirms the original time was never set.

If a deposit is uncertain, check its reference with the receiving account. Missing statements do not establish that a payment failed. Retry only with evidence of a failed credit. Review the saved receipt and record the reason for any manual resolution.

## Custody and notifications

- `people.custody` (the police and DOJ base roles in fresh departments, steward-scoped like the other people.* views): the profile shows prison time left (xt-prison: live `jailTime` state when online, `xt_prison` table when offline; Unknown when xt-prison is stopped) and the qbx_police ankle monitor (`metadata.tracker`). Live location stays with qbx_police's command.
- Properties list key holders (qbx_properties `keyholders`, behind `people.properties`). A holder is named only when the viewer may view that person; others are counted as restricted.
- Warrant issue/resolve and new sentences call the announce bus (`modules/announce`), which applies department choice and visibility. Retried requests announce nothing.

## Booking and overview (25 December 2026)

- **Booking from a report** (`booking.lua`): sentence, fine and warrant take the charges from the report on the server. `sql/004.sql` allows one sentence and one arrest warrant per report and suspect, so a retry or a second officer books nothing twice.
- **Alerts**: `people.profile` returns `alerts` with open warrants and BOLOs, each only for viewers who may read that record.
- **Time line** (`people.timeline`, behind `people.view`, `overview.lua`): reports, warrants, sentences, licence changes and vehicles, newest first, at most 40 of each. Each kind needs its own permission; restricted and sealed records are left out without a hint. Cars that were sold on are not in it.
