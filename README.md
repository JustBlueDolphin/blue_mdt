# blue_mdt

**Made with AI** for JustBlueDolphin’s Blue-Box MDT. Existing contributors and upstream projects retain their own credits.

A FiveM tablet for police, medical services, courts, defence and public administration. It combines a Department of Public Safety roster with private employee files, reports, warrants, court work and department-specific access controls.

[Download blue_mdt.zip](https://github.com/JustBlueDolphin/blue_mdt/releases/latest/download/blue_mdt.zip) · [Server installation](docs/QUICKSTART.md) · [How to use the MDT](docs/USAGE.md) · [Feature coverage](docs/FEATURES.md) · [Departments](docs/DEPARTMENTS.md)

## Key bindings in v0.5.1

Press **F11** or use `/mdt` while on duty. The MDT now registers only its own controls and leaves FiveM’s key mapping function intact. Start the optional `blue_keybinds` resource first to group the controls. If it’s unavailable, ox_lib handles registration. Existing key assignments keep their command names.

## Live dispatch and shared reports

The MDT runs entirely in FiveM and works on its own. Pair it with [blue_dispatch v2.1.1](https://github.com/JustBlueDolphin/blue_dispatch/releases/tag/v2.1.1) to follow an incident from the first call to the finished report.

| On duty | What to do |
| --- | --- |
| Check a call or find a unit | Open **F11 → Dispatch → Live dispatch**. Select a marker to see the call and its assigned units. The map refreshes every three seconds while the tab is active. Change assignments in `/cad`. |
| Work the same incident | Choose **Call details → Start report**. Other authorised officers choose **Open report**. Newly attached responders join editable internal drafts as officers reopen or refresh them. |
| Read comments and updates | **Dispatch updates** shows the latest 100 log entries alongside the report. Open calls refresh every ten seconds while the report is active. The officer's narrative stays separate. |
| Issue a vehicle BOLO | Look up the exact plate in **Vehicles** and choose **New BOLO**. On clean Qbox with `qbx_vehicles`, the alert follows the registration ID through plate changes. |

**Radar is included in Dispatch.** Its plate reader can flag vehicle BOLOs, active arrest warrants and missing driver licences for registered owners on stock Qbox. Confirm who is driving separately. Use `[` to toggle scanning and `]` to hold or release both readings. Choose **Front** or **Rear** and **Run this plate** for the registered make and model. See [radar setup and controls](https://github.com/JustBlueDolphin/blue_dispatch/blob/v2.1.1/docs/PAIRING.md#speed-radar-and-plates).

## Install

1. Back up the database and any existing MDT resource. Extract the release ZIP into your server's resources folder. Keep the resource folder named `blue_mdt` with `fxmanifest.lua` directly inside.
2. Start OneSync, oxmysql, ox_lib and qbx_core. Use qbx_management for police hiring offers. Add `ensure blue_mdt` after these dependencies.
3. Review [server settings](config/server.lua) and [enabled modules](config/modules.lua). Give the `blue_mdt.admin` ACE only to trusted administrators. It includes access to sealed records.
4. On first start, check migration and seeding messages. **Management → Department** lists job mappings. Use **Roles** to assign Supervisor or Command to people, then review **Permissions** for each role. A promotion in Qbox does not grant MDT permissions.
5. Open the tablet with **F11** or `/mdt`. The [quick start](docs/QUICKSTART.md) covers the build for this distribution.

### Connect Dispatch

For a paired install, add these entries after the dependencies above. Skip any resource already started earlier in `server.cfg`.

```cfg
ensure qbx_vehicles
ensure blue_mdt
ensure blue_dispatch
```

Keep `cad` enabled in [config/modules.lua](config/modules.lua) and leave the separate built-in `dispatch` module off. Choose individual links in `dispatchIntegration` in [config/server.lua](config/server.lua) and `mdt` in Dispatch's `shared/config.lua`. Both sides must allow a link. To keep one report per author, set `shareReports = false` in the MDT.

Dispatch uses local permissions by default. To share roles, first grant `cad.view` to responders and `cad.assign` to supervisors in **Management → Permissions**. Check each working department, including custom dispatcher jobs, before setting `mdt.permissions = 'required'` in Dispatch. This mode pauses Dispatch access if the MDT is unavailable. The [pairing guide](docs/DISPATCH.md) covers standalone operation, medical and bed links, and exports for other resources.

### Upgrading an existing department

[Back up the database and resource together](docs/QUICKSTART.md#updating-an-existing-server). Replace the complete resource and merge your settings into the supplied files. On first start, records migration 006 adds the shared-call key automatically. If one call already has several reports, **Open report** selects the oldest surviving one. The other reports and their access rules stay intact.

Servers upgrading from grade-based access also convert to named roles. Review assignments and choose an automatic base for new employees if needed. Converted departments start without one.

**Upgrading from a version with browser access?** This release runs entirely inside FiveM. Follow the [upgrade steps](docs/QUICKSTART.md#updating-an-existing-server) to remove the old service files, settings and any dedicated proxy route. Keep `web/build` for the in-game tablet.

## Working a shift

Open the top-left menu for pages or press **Ctrl+K** to search. Drag tabs to reorder them. Use the arrow next to your name for **Appearance** and **Shortcuts**.

| Task | Where to go |
| --- | --- |
| Save a police report | [Reports](modules/records/README.md#report-workflow). **Save draft** shares work with authorised readers. **Publish** marks it finished without changing who can read it. |
| Find a colleague, edit their profile or manage a local role | **Roster**. Filter by department or choose **My department**. |
| Add photos to profiles, evidence, cases and court filings | With [Arkser storage](docs/QUICKSTART.md#optional-arkser-photo-storage), use **Take photo** in game. **Paste link** accepts approved HTTPS images. |
| Check ranks, callsign prefixes or certification requirements | [Department guide](docs/DEPARTMENTS.md). The guide has 32 optional service profiles. |
| Hire, promote, demote, dismiss or change a police grade's title and pay | [PD Command](modules/pd/README.md). Qbox remains responsible for employee jobs and paychecks. |
| Record training, add a specialist unit or appoint a lead | **PD Command** or **Department training**. Use **Guide** for a draft or **Certifications** to start from scratch. |
| Check a role or see everyone affected by a rule | [Permissions](modules/management/README.md). Review the effective changes before saving. |
| Work from a warrant through to a filing | [On shift](docs/ON_SHIFT.md). Dashboard, citizen, report and court records link to one another. |
| Publish a shift instruction and track acknowledgements | [Notices](modules/bulletins/README.md). Target a department or an exact role. |
| Run recruitment or accept a public filing | [Applications](modules/applications/README.md). Publish a form and direct applicants to `/law applications`. |
| Hand an ICU patient over to another clinician | [Medical](modules/medical/README.md). Review the signed admission and step-down history. |
| Configure plea terms or review an expungement | [Sentencing](modules/people/NEGOTIATIONS.md) and the [justice workflow](docs/USAGE.md#court-defence-and-city-work). |

## Deployment notes

The stock package includes built assets, editable sources and a local copy of the shared UI kit. The live board is available when paired. Budget and the separate built-in Dispatch module start disabled. Changing department templates does not add jobs, change pay or assign staff. Review local record sharing before using the tablet for confidential RP material.

People search can use the registered character phone number without a SIM provider. On clean stock Qbox, `qbx_vehicles` supports read-only registration checks and BOLOs tied to the registered vehicle. Full VIN records, vehicle-linked reports and the vehicle list on citizen files require a compatible `blue_vin` resource. Specialist integrations such as Blue garage holds, loans, vehicle security and city budgets depend on their own resources. See [Feature coverage](docs/FEATURES.md) for the conditions and limits.

This is an independent resource. Qbox, ox_lib, oxmysql, the Blue UI kit, Svelte, Yjs, Tiptap, fonts and other dependencies belong to their respective contributors. The stock ZIP includes third-party notices.

## Licence

This resource uses the [Blue-Box Source-Available No-Resale License](LICENSE). You may run it on a FiveM server and share modifications for free under those terms. Keep the credits and disclosure, identify your modifications and leave the files open. Resale, paid bundles and escrow distribution are prohibited under this licence. See the [third-party notices](THIRD_PARTY_NOTICES.md) for dependencies covered by their own terms.
