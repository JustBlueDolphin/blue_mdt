# Working a shift in blue_mdt

**Made with AI** for the Blue-Box MDT. Third-party projects retain their own credits.

[Installation](QUICKSTART.md) · [Feature coverage](FEATURES.md) · [Department guide](DEPARTMENTS.md) · [Back to the README](../README.md)

For browser access, select **Browser access** on the right of the in-game MDT and enter the code at the displayed address. This option appears only on servers with the [optional website](BROWSER.md) enabled. In a browser, drop a JPEG, PNG or WebP onto an editable photo field, check the preview and choose **Upload image**. Use **Sign out** when finished.

## Get oriented

Choose the job you are working in Qbox and go on duty. Open **F11** or `/mdt`. Check the name and callsign in the top right. Read any required notice. Signing records your character and the version you read. The workspace is available when there are no outstanding required notices. You can still close the MDT.

| To do this | Use |
| --- | --- |
| Show the pages you can open | **Menu** or **M** and choose a section |
| Search across the MDT | **Ctrl+K** or **Search**. Try a name, phone number, plate, law, tag name or application title. Use `@Reyes` for a person, `#2041` for a record or `>new` for an action. |
| Search the current list | **/**. Use its status, type, date or department filters where available. |
| Start a new item where supported | **N** |
| Keep work nearby | Drag a tab to its new position. Pin with **Alt+P** or the pin icon. |
| Change tabs | **Ctrl+Tab** or **Ctrl+Shift+Tab**. Close a tab with **Ctrl+W**. |
| Revisit a file | Mouse Back and Forward buttons or **Alt+Left** and **Alt+Right** |
| Review shortcuts | **?** outside an input |

If a page is missing, check duty, the selected Qbox job, its department, your role and the enabled modules. Some jobs can read a shared record without being able to change it. Selecting a department in the directory does not switch your active job.

## Add a photo

Use **Take photo** on a staff profile, mugshot, evidence item, case or court filing you can edit. Frame the game view first. The tablet hides for the screenshot and returns while the file uploads. Wait for the preview, save any open form and check the photo on the record.

**Paste link** accepts an approved HTTPS image. Paste the full link and press **Enter** or **Use**. Anyone with a public image URL can open it outside the MDT. **Remove** unlinks the photo from the record. Ask a storage administrator if the hosted file also needs deleting.

## Patrol officer and field supervisor

1. **Dashboard** shows work for your role. Select an open warrant to check the person, photo when available and reason. Confirm before opening the file. Check the current status and expiry. A BOLO can concern a vehicle or person and has its own record.
2. In **Citizens**, verify the citizen ID before writing. Open warrants are first in **Warrants**. A medical alert under **Identity** contains only information released to the viewer. The clinical file has separate access controls.
3. Open **New report** from the citizen or the vehicle to preserve the link. Alternatively, start **Reports → Traffic stop**. Choose a report type, title and location. Append a template if useful. Add the involved people with the correct roles and attach evidence. Record charges against the correct suspect. Link related reports through a case. Check the evidence history when changing custody.
4. If authority is needed, use the warrant action on the relevant person or report. Check the subject, grounds, search scope if applicable and duration. Request review if you cannot issue it directly. A separate authorised reviewer signs or returns a request. Reopen the same request to correct it. Serve or withdraw an open warrant when the circumstances change.
5. Submit the report. The reviewing supervisor opens the queue, reads the evidence and either returns it with instructions or approves it. Check the originating report again after a correction. A returned report keeps its history.
6. For a processed suspect, use **Record sentence** on that suspect. Check each charge, count, participation and amounts. Choose the authorised deal or reduction and review the totals. **Mark as processed** writes the sentence. Reopen the receipt to check collection and custody outcomes before retrying anything. A pending or uncertain provider result needs review. Never collect the fine again just because a page reloaded.

A report can have several suspects. Finish one person and check their name and receipt before selecting the next. The direct citizen form is for an entry without a linked booking. See [Plea deals and suspect processing](../modules/people/NEGOTIATIONS.md) for the precise calculation, required grants and limits on combining reductions.

### Locate an existing incident

Use **Search** for an incident number or plate. The report keeps the registration recorded at the scene, even if a vehicle changes plates later. Selecting a tag opens its details. **View tagged reports** applies that tag to the accessible report list. Choose **Any tag** to clear it. Use **Manage tag** to edit the definition if authorised.

On stock Qbox, **Vehicles** supports a read-only lookup of an unambiguous registered plate when the stock vehicle service is available and there is no Blue VIN registry or prior VIN data. Check the owner and model match before relying on it. A stopped VIN service, a protected identity or conflicting registrations may prevent a result. The [coverage table](FEATURES.md) explains which vehicle tools need integrations.

## Roster, personnel and specialists

Open **Roster** for the shared Department of Public Safety directory. Find a person by name, ID or callsign. Filter by your own department or another visible service. Open the profile and use the available actions to change staff details. Changes use the same department and rank checks whichever directory view you used. A shared roster entry gives no access to another department's private training history.

- **Police command** can use **PD Command → Personnel**. **Hire officer** sends a nearby candidate an offer. They must be within 10 metres in the same routing bucket and accept within 45 seconds. A hire starts at Qbox grade 0. Someone with an existing job can keep it and choose police when ready. A full job list blocks the offer.
- **Employment** handles promotion, demotion and dismissal. Verify the target, current job and grade, select the permitted action, enter a reason and read the confirmation. Qbox seniority, MDT rank and boss or business authority all apply. A manual MDT role alone cannot change employment.
- **Ranks and pay** changes the name or whole-dollar amount of an existing eligible police grade. Check the amount per paycheck, the affected grade and the reason before saving. Qbox pays employees. Restore overrides before removing the resource. An MDT role's name and permissions are managed separately.
- **Department training** gives non-police services their own personnel history and catalogue. In **Certifications**, create a certificate, set its validity and optionally enable unit ranks. Issue it from the employee's file. Leads can change lower ranks within their own unit if authorised. Police starter units cover Speed, FTO, SWAT and Detective. A person can lead one unit and be a trainee in another. The department grade stays unchanged.
- **Guide** shows optional rank, certification and callsign references. Adapt them to your service before saving a certification or report template. Reading a suggested ladder changes no employee's grade.

See [Department management and training](../modules/pd/README.md) for restrictions, expiry, renewal and reset procedures.

## EMS and clinical staff

1. Open **Medical → Patients**, locate the person and verify their citizen ID. Check allergies and emergency contacts, then add authorised care notes. Only release the minimum relevant information through the disclosure workflow.
2. To start a stay, select **Intensive care → Admit to ICU**, give a reason and confirm. The dashboard shows up to six current admissions visible to you. **Medical → ICU** opens the full list. Select a name to continue the handoff.
3. An authorised clinician uses **Step down from ICU**, records a reason and confirms. If another clinician already acted, review the current file. Both signatures remain in the care history. This documents RP care and has no effect on a character's game health, beds or billing.

See [Medical and intensive care](../modules/medical/README.md) for the exact grades and permissions. An ordinary disclosure never includes the ICU handoff history.

## Court, defence and city work

- **Court staff** open **Court documents**, find the case number, verify the parties and linked reports, then review the filing. Use **Court calendar** to schedule the hearing. Check publication and redaction before exposing material on the public docket. A search warrant request needs a different signer. Defence users work through their permitted documents and hearings.
- **Expungement** starts on a settled sentence. A permitted justice user selects **Expunge sentence**, records the court's reason and confirms. Verify the citizen's ordinary history no longer lists it. Unresolved payments, deposits or custody block the action. A justice administrator with the necessary permissions can open **Review expungement orders** on the citizen, inspect the order and use **Restore sentence** with a new reason. Both decisions remain on file. Neither operation removes a report, reverses a payment or changes time served.
- **City and Justice** work through **Bills**. Write and send a bill for review. If returned, correct the text and resubmit. Check the text before opening voting. The voting copy is frozen. Eligible voters record decisions. Close the vote, choose an effective date where required, sign and check **Laws** or **Penal code** in the public portal. Budget operations require a separate configured city service.

## Internal notices and procedures

Use a bulletin for a general update. Use an SOP to maintain a procedure with a working draft, released versions and acknowledgements. Use **Notices** for an item staff must see on duty.

1. In **Notices → New notice**, pick the department and all staff or one exact role. Review title, message and expiry. Inherited permissions alone do not put senior ranks in a junior role's audience.
2. For a mandatory instruction, enable **Require acknowledgement** and confirm **Publish blocking notice**. Staff who are already working must acknowledge it to resume. Closing the tablet leaves the requirement outstanding. An acknowledgement applies to one version.
3. In **Manage**, inspect reads and signatures. Use **New version** for a correction or **Withdraw** to end circulation. Choose **Archive** for the earlier versions and receipts. See the [notices guide](../modules/bulletins/README.md) for expiry, recovery and audience rules.

## Forms and applications

**Applicants** can open **Applications** or use `/law applications` with a signed-in character. Choose an available form, complete the required fields, submit once and keep the receipt under **My applications**. Review any public feedback. If you need to correct a pending submission, withdraw it and check the current form before reapplying. Reuse matching answers only when they are still correct.

**Form owners** go on duty in the department that should keep the responses. Choose **Applications → Manage forms → New form**. Choose a template or build a questionnaire. Set the audience, editors and response viewers separately. Try **Preview**, save a draft, then **Open form**. The five starter templates cover police and EMS recruitment, promotion, transfer and court intake.

**Reviewers** choose **Responses**, then select an applicant by name and ID. Check question wording and the submitted version. Keep internal notes in the private field and place only shareable feedback in the applicant message. Confirm the decision and check the queue. An accepted application still needs the appropriate hiring, employment, assignment or court action.

**Close form** preserves receipts and decisions. **Delete** permanently removes the form and its submissions. See [Applications](../modules/applications/README.md) for restrictions and supported question types.

## Department administrators

### Set up a service

1. In **Management → Department**, check the service type, short code, jobs, minimum grade, logo, colour and duty requirement. Map an existing Qbox job. A department with the wrong type may have the wrong specialist tools.
2. Under **Roles**, map grades and order the ranks. Assign extra duties individually for an authorised member. Keep at least one administrator able to open Management and Permissions.
3. Open **Permissions**. Choose the department, select **By role** for one rank or **By permission** to compare ranks. Search by action or permission key. Follow the source of an inherited rule before changing it. A lower rank's denial can block a higher rank. Use **Review changes** and check who will be affected before saving.
4. Under **Sharing**, review the receiving departments for each record type. Use record access controls for individual restrictions. Audit significant changes. Test a junior member, a senior member, a different department and an off-duty character.

Choose the service type before accepting applications. An existing form, even a closed one, protects its department type so staff and applicants can keep accessing submissions. To launch a different service, create a separate department. You can rename the existing service without losing forms. Deletion also requires an empty department with no notice history, training records, evidence lockers or active payroll overrides.

Only server administrators see global tag usage counts. Removing a tag clears it from every record that uses it, including restricted records. Review the scope before confirming.

### Limit a category

In **Permissions → Categories**, select **Reports**, **SOPs** or **Bulletins** and choose a category. Use **Hidden**, **View only** or **View and edit** for the default. An exception replaces the category default for that assigned role. When several assigned roles have exceptions, the most restrictive exception wins. Ordinary permissions, sharing, seals and other restrictions still apply. Department administrators retain their category recovery access.

For example, set **Reports → Investigation** to **Hidden**, an investigator role to **View and edit** and a reviewer role to **View only**. Give both roles the necessary report permissions. Check a person who holds both roles, then verify that a cadet cannot find the report in a list or open a saved link. Reset the category with **View and edit** and **Use default** for every role.

### Set the global baseline

Only a server administrator can change **Permissions → Everyone**. It starts empty. This is the baseline for active MDT staff across all departments, including future ones. It never enrols a civilian. Select only the rights every department needs, check **Granted only**, review and save. Explicit role denials, duty and record controls still apply. Removing a baseline grant leaves independent grants in place.

For application audiences, **Everyone** means any signed-in character eligible to use the public portal. This audience setting grants no MDT staff permission.

## Civilian portal

Open `/law` for published laws, `/law penal` for the penal code, `/law docket` for the public calendar, `/law documents` for published filings or `/law applications` for available forms. The commands use the Legislation module. A server can also open the [application portal directly](../modules/applications/README.md). Only use fictional information for your character.

## When a save is refused

- If someone else edited the file, reload the current version, compare the change and reapply only what is still needed.
- If a required notice appeared, acknowledge it, return to the open draft and confirm it saved before moving on.
- For a missing provider, check the [setup notes](QUICKSTART.md) and the resource status. Keep payment and custody receipts for reconciliation. Do not issue a second sentence to force an integration to retry.
- For a permissions problem, have an administrator check **Permissions → By permission**, the selected job, the category and the record access list. Avoid granting server-wide administration to fix one person's access.
