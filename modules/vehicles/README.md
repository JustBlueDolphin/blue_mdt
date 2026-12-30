# Vehicles and weapons - module C

**Made with AI** for the stock Qbox and dispatch integration. Existing contributors retain their credits.

Owns only `modules/vehicles/` and `web/src/modules/vehicles/`. Original implementation; no ps-mdt content used. Officer mutations use checked MDT transactions, revisions and audit; garage reconciliation uses the module-bound F1 system writer described below. All external exports are guarded by resource state and pcall.

## Lookups and field work

On a clean Qbox setup, enter the full registered plate in **Vehicles** and choose **Look up vehicle**. The registration is read only. The check requires `qbx_vehicles`, `vehicle.view`, `vehicle.create` and access to any registered owner. It checks for a single registration matching the stored vehicle properties. A duplicate plate, including a difference only in case or surrounding spaces, prevents a match.

- Select **New BOLO** on the registration, enter a title and choose **Create BOLO**. Alternatively, open **BOLOs → New BOLO**, choose **Vehicle**, enter the exact plate and select **Look up vehicle** before creating the alert. Choose **Person** to search for a citizen.
- Open an alert from the registration or **BOLOs**. An editor can **Close BOLO** even if the registration later becomes unavailable. Reopening needs a readable subject. Creation requires `bolo.create` and changes require `bolo.edit`.
- A stock BOLO stores `q:<player_vehicles.id>` as its subject. The MDT resolves the current plate when reading the alert. If a plate changes hands, the BOLO stays with the original vehicle. No VIN record or extra database table is created.

Stock registration lookup requires `dispatchIntegration.stockVehicles` in [config/server.lua](../../config/server.lua) to be enabled. A stopped VIN provider, an existing VIN registry table or earlier MDT vehicle records prevent this fallback. A stock registration offers no VIN history or stolen status. The full VIN workflow below requires a compatible registry.

Use **Look up vehicle** with a plate or VIN. Compare the displayed plate with the registration, then
start a report or BOLO from the vehicle. The citizen profile also supports a BOLO with the person selected.

**Open BOLOs** on the dashboard clears earlier searches and shows active alerts. You can enter an exact current plate in **BOLOs** or global search to find alerts linked to a stock or VIN registration you may read. Turn off **Open only** to include closed alerts.
After a plate change, search Vehicles by the full current plate or VIN. The registration and its subject
links use the current plate. A report keeps the plate recorded at the incident.
An editor can close a vehicle BOLO when its VIN is scratched or the registry is unavailable. The alert keeps its original subject. The close action sends only the alert ID and returns confirmation.
First lookup and first impound copy the current theft status. Lists, links and details use the live registry for subsequent changes while preserving pending journal entries.
The vehicle panel on a report uses `vehicles.vehicle.get` with `summary: true` to show the owner,
stolen status and BOLOs. It omits loan, security and history details. Open warrants are checked separately
under the viewer's permissions. A failed lookup is labelled unavailable.

**Record weapon I hold** records an observation. **Locate a weapon** requires an exact serial and a
reason. A police hold also needs a reason and confirmation.

## Features and permissions

Vehicle acquisition uses exact registered plate or VIN. `vehicle` is an ownerless external-entity record with police-type stewards, following the core person envelope pattern. Existing department-owned imports are projected as ownerless for both envelope access and paginated SQL; their visibility, tags and ACL remain authoritative. Stolen/recovered actions require both the corresponding action permission and `vehicle.edit`. A definite VIN refusal restores the prior journal status; unknown failures retain intention.

The `vehicle`, `bolo`, `impound` and `weapon` record types each register `.view`, `.create`, `.edit`, `.delete`, `.access`, `.seal` and `.publish`. Review the following initial direct grants for fresh departments in **Department → Permissions**.

| Role | Grants |
| --- | --- |
| Police and DOJ base roles | View all four types and create BOLOs |
| Police base role | Also create vehicle and weapon records and use `vehicle.security` |
| Police Supervisor | Edit all four types, create impounds and use `vehicle.stolen`, `vehicle.recovered` and `impound.hold` |

Creating an impound also needs `impound.edit` for the journal updates. Review existing impound grants after upgrade. `vehicle.finance`, `impound.release`, `weapons.locate` and `vehicles.manage` have no initial direct grants. Administrator access and explicit denials still apply. Sharing is read-only.

Weapon registry acquisition inspects only the officer's own ox_inventory inventory, requiring an unambiguous exact serial. Registered metadata is a display name, never a citizenid. Observations append to the indexed `blue_mdt_vehicles_owners` history in the same checked transaction. Normal view permission exposes recorded history, not a fresh server-wide location. Legacy history is preserved; the legacy current-holder field is withheld from detail replies.

Live locating is a separate `weapons.locate` operation with required nonblank free-text reason. Every valid authorised attempt logs a fresh completion audit, including throttled attempts. The foundation result field is boolean (true only when a holder is returned). Details contain serial, reason, outcome (found, cached, not_found, inventory_unavailable, scan_limit, rate_limited or integration/permission failure), and the holder citizenid for found/cached results. No mutable audit table is reused. A 10-second per-actor cooldown and global in-flight lock prevent concurrent scan storms. One GetPlayersData call supplies identities; inventory checks yield every eight players and stop at 256. A serial-indexed in-memory observation table caches successful locations for 10 seconds, capped at 128 entries; it is separate from normal registry/history responses. No full-table persisted inventory JSON scan remains. Missing inventories yield an explicit unavailable result after the bounded scan; duplicate or inaccessible holders return the same not-found result. Results cover online inventories only and are point-in-time observations.

## Impounds and reconciliation

`/mdtimpound` checks vehicle existence/type, officer distance (six metres), routing bucket and every supported GTA seat (-1 through 15). Network ownership is not required for parked vehicles. Authoritative VIN resolves the player vehicle id. Lot drop-off zone, reason, fee and hold duration are server controlled. Options expose only lot key/label and public reason policies; command errors explain permission, drop-off-zone, identity, occupied-seat, garage-state and service failures and include the returned refusal code; unknown codes stay visible.

Creation and release share a vehicle lock. A refused seizure becomes `failed`. A seizure with an unknown outcome stays in `needs_review`. If the officer loses permission before the final write, the pending record remains available for a manager to review.

A refused release returns the garage error and keeps the seizure `active`, including its fees and any police hold. A permitted officer can retry after the refusal is resolved. A release with an unknown outcome stays in `releasing` until the garage confirms the car has left or a manager reconciles the record. Only a confirmed administrative release records waived fees.

### Reviewing older failed releases

Earlier versions could mark an existing impound `failed` when a lot refused release. Failed seizures use the same status. The MDT leaves these historical records closed. The garage exports identify the vehicle but omit the current order ID and originating resource, so the MDT cannot verify whether a later seizure has replaced the original one.

1. Have a records manager inspect the impound history. Confirm the status changed from `active` to `releasing` and then `failed` for the same MDT impound ID and registered vehicle ID. Record the lot, refusal and time. A plate or refusal code alone is insufficient.
2. Have a garage administrator independently check the impound audit for that vehicle in `/garageadmin`. Confirm that the seizure has `orderId` equal to the MDT impound ID and `resource` equal to `blue_mdt`. Check for a later collection, release or replacement seizure.
3. Before treating the vehicle as still held under that order, have an authorised operator verify the current garage record read-only. The vehicle must be `impounded` at the same lot. Its `blue_garages_impounds` row must match the registered `vehicle_id` and carry the same `metadata.orderId` and `metadata.resource`. Stop if evidence is missing, conflicting or changing. Refer the case to the garage administrator.
4. Document the verified outcome and both IDs in the incident file. If release is still authorised, lot staff can use the normal garage release process after checking all holds and fee rules. Confirm the result in the garage audit. Leave the historical MDT entry intact. Do not edit database rows, repeat the seizure or lift a police hold to repair a record.

### Reconciliation

Before blocking another seizure, and when opening an impound detail, GetVehicleStatus reconciles unsettled records even across departments or read-only sharing. Stored/out and not_found (deleted/scrapped) garage rows are settled; impounded, quarantined, transition and unknown states remain busy. Transition returns busy only for this attempt; there is no sticky cache, so retry after the garage operation finishes. Read-only viewers receive the settled record and stopped estimate clock.

F1 landed during this fix round. Reconciliation captures the module-bound mdt.system() writer at load time. Its check reloads the record and verifies the garage state under the foundation record lock. A fixed-field expected-status/vehicle-id CAS sets released (or failed with externalError=reconciled_not_held when a pending or needs_review seizure was never held by garages), releasedAt and reconciled; callback input cannot select its fields or status. The system writer preserves ownership, ACL, tags and seals, invalidates policy and records its foundation system audit. The module adds a system revision and system:reconcile audit with nil actor, plus a change broadcast. The supplied officer never needs edit rights on the old record. There is no module-local mutation exception.

A holder of vehicles.manage plus record edit rights can resolve an unsettled record with a required reason and fresh garage-status check. Missing garage rows allow failed/released; transition and quarantine remain busy. No external effect is retried automatically. A garage removed=true result records failed with externalError=removed_unregistered rather than an active impound.

Successful MDT seizure closes up to 50 matching editable BOLOs. Every other impound (lot staff, tow drivers) closes them too, through the garages `afterImpound` hook (below). Foreign/sealed records retain protections. Editing a BOLO merges its payload so resolution markers survive. `bolos.open` uses one permission-filtered COUNT, without fetching/auditing a discarded page.

## Phase 2.5 (build B)

- **VIN history** reads as sentences (`history.js`): registration, dealer and private sales with price, the buyer as a person chip (blue_vin now records `to`), transfers, impounds (lot, officer, reason), owner collection with the amount paid, staff release, papers, plate changes, stolen/recovered, restamps.
- **Security** (`vehicle.security`): GPS tracker, alarm tier, immobiliser and jammer from blue_vehiclekeys `GetVehicleSecurity`. Unavailable shows as unavailable.
- **Loan** (`vehicle.finance`, nobody by default, each view audited): blue_dealerships `GetFinance`. "No loan" only when the export answered; an unavailable export is never shown as no loan. blue_dealerships has no code that creates loans yet, so today every vehicle shows no loan.
- **Impound and police hold**: with `impound.view` the vehicle page shows an impounded car's lot, reason, officer and what the owner pays to collect (garages `GetImpound`). `vehicles.impound.hold` sets or lifts the hold in blue_garages (`SetPoliceHold`) with the officer and a required reason; it needs `impound.hold` and `vehicle.edit` on the vehicle (never through sharing), saves a revision and an audit row and pushes `vehicles.changed`. While held the owner can't collect and lot staff can't release; an MDT release answers `police_hold` and the impound record stays active. A hold asked for during a collection wins (garages refunds and keeps the car); one that arrives as the collection commits answers `too_late`, and the page says so. Revision history of a scratched (or unreadable) vehicle is withheld through the record type's `hideRevisions`. `blue_vin:stolenChanged` takes only the VIN: the status is read from `IsStolen`, only a stolen record becomes recovered, and the note stored is always `blue_vin`. BOLO announcements pass the VIN as a function that announce resolves at delivery.
- **Storage is billed** by blue_garages when the owner collects: lot fee + daily storage, capped, both set in game on the /garageadmin Settings page (`impoundStorageDaily`, `impoundStorageCap`). The impound page shows the garage's live charge while the car is in the lot. The MDT keeps no rates of its own any more (the `reasons` table has only the lot fee and hold hours); administrative release still waives everything.
- **BOLOs close on any impound**: the module registers a garages `afterImpound` hook at load and again whenever blue_garages starts. The hook only starts a thread; the thread finds the car's open BOLOs (up to 50, any department) and closes each through the module's system writer after re-checking that garages holds the car, with `resolvedBy` = the MDT impound id or the garage operation id, a system revision, a `system:impound` audit and a push.
- **blue_vin events**: `blue_vin:stolenChanged` (from `/vinstolen` and other scripts) sets an existing MDT vehicle record to `stolen`/`recovered`, and `blue_vin:scratched` to `scratched`, both through the system writer after re-reading blue_vin (a spoofed event changes nothing). Changes the MDT made itself (`via = 'blue_mdt'`) are left to its own callback. System revisions carry the status only, never the title (which holds the VIN). Records are never created from an event.

## Dispatch and the vehicle page

- `exports.blue_mdt:ActiveBolos()` returns open BOLOs as `id, text, created` and `plate, model` or `name`. A VIN-free server can provide person BOLOs even without a vehicle provider. A clean Qbox installation with `qbx_vehicles` also provides vehicle BOLOs. Handle `nil, 'integration_unavailable'` during startup or while an installed VIN service is stopped, and `nil, 'integration_failed'` on feed query failure.
- `exports.blue_mdt:PlateFlags(plate)` returns `{ owner?, flags }` for the automatic plate reader. A red `warrant` flag means an open, unexpired, unscoped warrant. An amber `licence` flag requires an explicit `false` or `0` in `metadata.licences.driver`. Missing licence information produces no warning. The People module must be active. An unavailable, ambiguous or protected match returns empty flags without owner details.
- The server exports omit restricted, sealed and ACL-tagged records. They have no acting officer or departmental context. The caller controls who sees the results.
- In `dispatchIntegration`, disable `bulletins` or `plateFlags` to clear the corresponding feed. Disabling `enabled` clears both. A disabled BOLO feed returns an empty table. Plate checks return `{ flags = {} }`.
- `vehicle.get` also returns `ownedBy` (the department that a garage car is assigned to, so it never shows "Unregistered owner"), `smog` (band from blue_mechanic, only for registered cars) and `bolos` (open ones the viewer may read).

## Registrations and integrations

Callbacks (all prefixed `vehicles.`):

- `impound.hold`: impound.hold + vehicle.edit on the vehicle, required reason to set.
- `{vehicle,bolo,impound,weapon}.list`: corresponding view, server pagination/sqlFilter.
- `{vehicle,bolo,impound,weapon}.get`: corresponding view, record policy rechecked after reads. Impound get may reconcile with the F1 system writer and therefore is not read-only.
- `lookup`: vehicle.create and vehicle.view, explicit acquisition.
- `stolen`, `recovered`: vehicle action and vehicle.edit on the record.
- `bolo.save` checks creation or edit rights and subject view. Stock vehicle requests supply the subject ID and the plate shown to the officer. The server checks both again before writing. `bolo.close` requires `bolo.edit` on a vehicle BOLO and changes only its status. `bolo.delete` requires `bolo.delete`.
- `impound.options`: impound.view; `impound.create`: create + edit; `impound.release`: release + edit.
- `impound.resolve`: vehicles.manage + record edit, validated reason/status.
- `weapon.observe`: weapon.create, or weapon.edit on an existing record.
- `weapon.locate`: weapons.locate, required reason, final permission recheck and people.view on the resulting holder.

All read-only callbacks declare `read = true`. Ingestion, audited locating and reconciliation callbacks are mutations. BOLO details use `bolo.notes` with `bolo.view` and `bolo.edit`. The dashboard reads `bolos.open`. Lists and detail pages use `vehicles.changed` to refresh records. Use `/mdtimpound` for impoundment.

blue_vin: GetVinByPlate, GetRecord, GetHistory(public=false), IsStolen, GetEntityVin, GetVin (BOLO matching only, never shown), ReportStolen, MarkRecovered, events `blue_vin:stolenChanged` and `blue_vin:scratched`. blue_garages: GetImpoundLots, GetVehicleStatus, ImpoundVehicle, ReleaseImpound with the real officer source, GetImpound, SetPoliceHold, RegisterHook('afterImpound'). blue_vehiclekeys: GetVehicleSecurity. blue_dealerships: GetFinance. ox_inventory: GetInventoryItems. qbx_core: GetPlayersData. Existing trusted-resource settings already include blue_mdt; no integration configs were edited.

## Known limits

The current garage ImpoundVehicle contract requires a lot drop-off zone. Scene seizure needs a garage-owned export with the same validation and durable operation guarantees; this module cannot safely bypass that contract. UI and instructions explicitly say lot drop-off zone.

blue_vin SearchRecords accepts one exact VIN or a paginated plate filter, not an arbitrary set of VINs. It cannot safely batch an MDT page. A cached scratched flag would expose freshly scratched identities until refreshed. Live GetRecord redaction therefore remains (bounded by page size, at most 50 calls); counts may include entries withheld after scratching. A garage/VIN resource change is outside scope. A true batch visibility/title export is requested below. Exact acquisition and searches of existing MDT entries remain supported; partial external plate discovery is deferred.

VIN dates use created_unix; weapon history explicitly selects UNIX_TIMESTAMP(observed_at). Module-local date normalisation additionally handles formatted provider strings and millisecond timestamps. Vehicle history is the latest 50 provider events; weapon history pages in groups of 25. Displayed plate outside seizure is a labelled officer observation. Arbitrary stash/evidence inventory observations are not implemented. Previously learned identifiers cannot be revoked retroactively.

Vehicle envelopes use the batch envelopes(ids) hook with one id-only SELECT, avoiding per-row LONGTEXT loads (n5). Locate results reuse the person RefChip; dev record labels/icons match production and manage controls reflect vehicles.manage plus impound.edit (n8). n4 is resolved by the system transition for read-only viewers rather than a display-only annotation.

Made with AI.
