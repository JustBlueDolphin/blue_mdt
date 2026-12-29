# Feature coverage

**Made with AI** for the Blue-Box MDT. This checklist describes the stock distribution. A server can disable modules, change grants or add optional providers.

[How to use it](USAGE.md) · [Server setup](../README.md#install) · [README](../README.md)

**Included** means the release supplies the workflow. **Configurable** needs a server setting, form, mapping or permission. **Partial** identifies a specific limit. **Integration** requires a companion resource for all or part of the workflow.

## Search, navigation and dashboard

| Capability | Coverage | Behaviour |
| --- | --- | --- |
| Web access | Optional | Off by default. The [private staff website](BROWSER.md#private-staff-setup) requires Tailscale Serve, a staff grant, a two-minute in-game code and an on-duty character. Records, roles, notices and live documents are shared. Dispatch, proximity and custody actions remain in FiveM. |
| Global search | Included | **Search** beside the tabs or **Ctrl+K** opens a dropdown of permitted people, officers, reports, cases, laws, documents, tags and other registered records. Open forms you qualify to answer. Private application answers and review notes stay out of search. |
| Advanced filters | Included | Page-specific filters include report status, report type, tags, authorship, department, rank, audience and dates where relevant. A tag result links to reports visible to that user. |
| Tabs | Included | The Watch MDT charcoal and amber top bar has a hamburger **Menu** (**M**). Tabs support pinning, drag to reorder, a visible destination, history navigation and keyboard shortcuts. Up to 12 tabs. |
| Active warrants and BOLOs | Included | Action lists link to the appropriate records. Open warrants show a name and the stored mugshot where available, with confirmation before opening. |
| Notices | Included | An unread summary, a targeted inbox, receipts, deadlines, revisions and withdrawals. Required notices block ordinary staff work until the current version is acknowledged. |
| Intensive care | Included | Current admissions on the clinical dashboard and ICU list. Signed admission, step-down and history are separate from public alerts. See [Medical](../modules/medical/README.md). |

## Citizens, employees and medical files

| Capability | Coverage | Behaviour |
| --- | --- | --- |
| Identity | Partial | Character name, ID, mugshot, date of birth, job and permitted identifiers. A phone number can come from the current or last SIM or the character record. No editable alias directory or extra-number address book. |
| Image storage | Optional | [Arkser and screencapture](QUICKSTART.md#optional-arkser-photo-storage) support mugshots, staff photos, evidence, cases and court attachments. A paired browser can drop, paste or select files with an Arkser token on the server. Approved HTTPS links and existing FiveManage URLs also work. |
| Priors and linked records | Included | Citizen timeline, reports, arrests and sentences, licences and warrants respect visibility. Active warrants come first. |
| Judicial expungement | Included | An authorised justice user can hide a settled sentence with a signed reason. Authorised justice administrators can review and reverse it. No destructive history purge, refund or release from custody. |
| Government personnel | Included | Combined DPS roster, duty and unit information, callsign editing in **My profile**, named access roles, department training records and separate certification ranks. |
| Job and department management | Partial | A linked Qbox job and minimum grade establish department eligibility. Qbox retains employment, ranks and payroll. Police managers can hire with consent, change grades, dismiss and maintain eligible grade titles and pay. Other departments use shared personnel and training tools. No universal job creation or nested subdepartment payroll editor. |
| Private medical charts | Included | Clinical records per character, care notes, allergies, medication, emergency contact, assessments, selected disclosures and ICU handoffs. Access requires the appropriate service and permissions, with the server administrator override documented in the module guide. |
| Medical tags and death records | Partial | Structured clinical fields, alerts and death documentation. No separate designer for medical tags or configurable autopsy report flag with a dedicated time-of-death field. |

## Incidents, reports and sentencing

| Capability | Coverage | Behaviour |
| --- | --- | --- |
| Police reports | Included | Staff with access see **Draft** work. Editors can **Save draft**, **Publish** without approval, **Save changes** or **Revert to draft**. Only drafts can be deleted with permission. |
| Other reports | Included | Non-police owners keep submission, review, return, approval and reopening. For all reports, status leaves public visibility, sharing, category rules, record access and seals intact. |
| Report categories | Partial | Incident, arrest, traffic, use of force, investigation and other. Departments can limit access to each category. The release uses predefined types and icons. It does not include a Font Awesome category or renderer builder. |
| Report templates | Included | 16 suggested templates and editable departmental wording. Append text to existing notes. Multiple users can work in the shared document editor. |
| Dockets, subpoenas and specialist reports | Partial | Court filings, calendar, published documents and clinical files have their own workflows. There is no arbitrary renderer selector for general, criminal, civil, subpoena and medical formats. |
| BOLOs and notices | Included | Dedicated BOLO, bulletin and notice records with their own audiences and lifecycles. A report flag cannot turn an incident into a blocking notice. |
| Incident participants and links | Included | Record suspects, officers, witnesses and other involved people, link evidence and group related reports in a case. Charges and booking outcomes belong to individual suspects. |
| Per-suspect terms | Configurable | Principal, accomplice and accessory roles, counts, time, fine, parole, RP points and licence points. Edit permission and reasons apply. Mark a suspect processed to create the linked sentence. |
| Negotiated outcomes | Configurable | Named plea deals with time and fine rates. Class-wide accomplice, accessory and parole rates. A separate authorised reduction of up to 50% cannot be stacked with a deal, participation discount or manual fine or jail change. [Exact rules and permission keys](../modules/people/NEGOTIATIONS.md). |
| Consequences | Integration | Collection and custody use the configured providers. Parole and both point types are recorded on the sentence. The MDT does not run a parole service or automatically suspend licences from points. |
| Warrants | Included | Request, review, sign, return, serve and track expiry from a person or linked incident. Cases group the underlying reports. Search warrants retain their scope. |

## Tags, charges, documents and configuration

| Capability | Coverage | Behaviour |
| --- | --- | --- |
| Tags | Partial | Search, name, description, colour, department availability, public visibility and record access. Only server admins see total usage. Certifications are managed separately. Tag text colours and arbitrary icons are not editable independently. |
| Penal code | Partial | Published offences have codes, classes, descriptions and sentence amounts. The legislation process manages amendments. Felony, misdemeanor and infraction rates are configurable in People settings. No free-form offence heading or class designer, per-class icons or stored per-offence parole overrides. |
| Documents | Partial | SOPs, internal briefings and bulletins have categories, authors, visibility and shared editing. Release and acknowledge SOP versions. Individual document access and per-category limits apply. There are no threaded comments or arbitrary category icons. |
| Licences | Partial | View saved Qbox licence metadata. Grant and revoke configured keys. The [stock configuration](../modules/people/config.lua) permits ID, driver and weapon changes. A custom key also needs the consuming resources to recognise it. No in-app expiry or licence-type builder. |
| Branding | Partial | Department name, short code, colour and logo settings. Default assets and styling can be edited in the supplied source. No separate global theme or per-job branding designer. |
| Department guide | Included | [Browse 32 optional service profiles](DEPARTMENTS.md#profiles) for rank and certification suggestions. Choosing a template leaves existing employees and job assignments unchanged. |
| Vehicles | Integration | Stock Qbox supports a read-only, single-plate search with `qbx_vehicles` for authorised registrars on a clean installation. The lookup checks the registered plate, vehicle properties and owner access. Full VIN files, stolen flags, registration history and VIN-based citizen links need a compatible VIN service. Additional vehicle holds, finance and security tools depend on their providers. |
| Dispatch and Budget | Integration | Disabled in this distribution. Review dependencies and local routing before enabling either. The optional budget workflow uses `blue_city`. |

## Forms, roles and access

| Capability | Coverage | Behaviour |
| --- | --- | --- |
| Applications builder | Included | Five starting templates, blank forms, seven question types, required fields, question order and preview. Set access independently for applicants, editors and readers. [Form guide](../modules/applications/README.md). |
| Applications lifecycle | Included | Open to all signed-in characters, selected jobs or active roles. Private reviewer notes, applicant feedback, withdrawal, correction, closure, reopening and confirmed permanent deletion. A successful application does not automatically hire, transfer or promote a person. |
| Role manager | Included | Named roles carry direct permissions. Compare them by role or action. Priority protects role administration only. A higher priority never carries another role’s permissions. |
| Everyone | Configurable | An empty-by-default grant baseline shared by active departments. A server administrator controls it. Explicit denials win. It has no effect on who can log in as a civilian. |
| Department base role | Configurable | A fresh department’s base role uses the department’s short name and applies to qualifying employees. A super-admin manages it. **Supervisor** and **Command** require explicit assignment. [Existing departments keep prior scopes](QUICKSTART.md#upgrade-and-check-access). |
| Individual assignments | Included | New grants require qualifying employment and apply with the matching active job. Qbox promotions do not assign roles. Permission and priority checks limit delegation. |
| Category limits | Included | Departments can narrow Reports, SOPs and Bulletins to hidden, read-only or editable by default and by assigned role. Seals, duty, record access and ordinary permissions remain in force. |
| Operational controls | Included | Permissions cover individual actions, including staffing, reports, expungement, medical work, charges, documents and forms. Some server-level choices stay in Lua configuration. Read [Management](../modules/management/README.md) before delegating privileged access. |
