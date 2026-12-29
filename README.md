# blue_mdt

**Made with AI** for JustBlueDolphin’s Blue-Box MDT. Existing contributors and upstream projects retain their own credits.

A FiveM tablet for police, medical services, courts, defence and public administration. It combines a Department of Public Safety roster with private employee files, reports, warrants, court work and department-specific access controls.

[Download blue_mdt.zip for v0.4.0-rc.1](https://github.com/JustBlueDolphin/blue_mdt/releases/download/v0.4.0-rc.1/blue_mdt.zip) · [Latest stable release](https://github.com/JustBlueDolphin/blue_mdt/releases/latest)

[Server installation](docs/QUICKSTART.md) · [How to use the MDT](docs/USAGE.md) · [Feature coverage](docs/FEATURES.md) · [Departments](docs/DEPARTMENTS.md)

## Install

1. Back up the database and any existing MDT resource. Extract the release ZIP into your server's resources folder. Keep the resource folder named `blue_mdt` with `fxmanifest.lua` directly inside.
2. Start OneSync, oxmysql, ox_lib and qbx_core. Use qbx_management for police hiring offers. Add `ensure blue_mdt` after these dependencies.
3. Review [server settings](config/server.lua) and [enabled modules](config/modules.lua). Give the `blue_mdt.admin` ACE only to trusted administrators. It includes access to sealed records.
4. On first start, check migration and seeding messages. **Management → Department** lists job mappings. Use **Roles** to assign Supervisor or Command to people, then review **Permissions** for each role. A promotion in Qbox does not grant MDT permissions.
5. Open the tablet with **F11** or `/mdt`. The [quick start](docs/QUICKSTART.md) covers the build for this distribution.

### Upgrading an existing department

[Back up the database and resource together](docs/QUICKSTART.md#updating-an-existing-server) before starting this version. The first start converts existing grade-based access into named roles. Review assignments and choose an automatic base for new employees if needed. Converted departments start without one.

## Optional self-hosted website

The website is **off by default**. F11 works on its own. For remote staff, follow the [private setup guide](docs/BROWSER.md#private-staff-setup). Open [docs/WEB_SETUP.html](docs/WEB_SETUP.html) from the extracted ZIP to prepare settings offline. Tailscale Serve gives approved staff an HTTPS address without a public MDT port or a domain purchase.

Staff connect to Tailscale, go on duty and pair from **F11 → MDT tools → Browser access**. Their usual MDT permissions still apply. [Pairing and photo uploads](docs/BROWSER.md#pair-a-browser) work with the same records as the tablet.

## Working a shift

Open the top-left menu for pages or press **Ctrl+K** to search. Drag tabs to reorder them. Use the arrow next to your name for **Appearance** and **Shortcuts**.

| Task | Where to go |
| --- | --- |
| Save a police report | [Reports](modules/records/README.md#report-workflow). **Save draft** shares work with authorised readers. **Publish** marks it finished without changing who can read it. |
| Find a colleague, edit their profile or manage a local role | **Roster**. Filter by department or choose **My department**. |
| Add photos to profiles, evidence, cases and court filings | With [Arkser storage](docs/QUICKSTART.md#optional-arkser-photo-storage), use **Take photo** in game or drop, paste or choose a file in the browser. **Paste link** accepts approved HTTPS images. |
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

The stock package includes built assets, editable sources and a local copy of the shared UI kit. It ships with Budget and Dispatch disabled. The Blue-Box server keeps its own module choices. Changing department templates does not add jobs, change pay or assign staff. Review local record sharing before using the tablet for confidential RP material.

People search can use the registered character phone number without a SIM provider. On a clean stock installation, `qbx_vehicles` supports a read-only registration check for a unique plate. Full VIN records, vehicle-linked reports and the vehicle list on citizen files require a compatible `blue_vin` resource. Specialist integrations such as Blue garage holds, loans, vehicle security and city budgets depend on their own resources. See [Feature coverage](docs/FEATURES.md) for the conditions and limits.

This is an independent resource. Qbox, ox_lib, oxmysql, the Blue UI kit, Svelte, Yjs, Tiptap, fonts and other dependencies belong to their respective contributors. The stock ZIP includes third-party notices.

## Licence

This resource uses the [Blue-Box Source-Available No-Resale License](LICENSE). You may run it on a FiveM server and share modifications for free under those terms. Keep the credits and disclosure, identify your modifications and leave the files open. Resale, paid bundles and escrow distribution are prohibited under this licence. See the [third-party notices](THIRD_PARTY_NOTICES.md) for dependencies covered by their own terms.
