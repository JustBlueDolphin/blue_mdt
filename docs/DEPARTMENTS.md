# Department guide

**Made with AI** for the Blue-Box MDT. Department facts were checked against the ONX community wiki and supplied reference screenshots.

## Using the guide

Open **Department → Department guide** or choose **Department guide** from the roster. A recognised roster filter opens its service reference. Use the service selector to browse the other profiles. The search box matches a title, callsign prefix, qualification or requirement. A dash means the reference did not specify a prefix. The guide contains no staff records.

The roster and training file always use the department's actual Qbox job and MDT membership. Choosing a different service in the guide leaves those unchanged. A callsign prefix is a radio convention, independent of a grade number. An access role controls the actions someone may take in the MDT. A unit rank belongs to one certification.

## Example shift

1. An EMS supervisor opens **Department training → Guide** and checks **Flight**. The reference calls for an EMT with a helicopter licence.
2. With catalogue management access, select **Add**. Check the requirements, validity period and suggested unit ranks. The draft stays local until **Create certification** is pressed.
3. Check the employee's eligibility under local policy. Requirements in the guide are guidance for the reviewer. The MDT does not infer qualifications from job names or external licence data.
4. In **Certifications**, choose **Add member**, select an eligible colleague and choose **Flight Medic**. The assignment stays in this department. A separately authorised lead can advance lower ranks within that unit.
5. Select **Members** in the guide to open an existing unit. Archived certifications must be restored through the catalogue. The guide never reactivates them.

The same flow works for police, justice, legal and civil departments. Only templates of the active department type offer an **Add** action. Its column names the department receiving the draft. If two police departments share a syllabus, a chief can use the other service's reference to draft a qualification for their own officers. The other service's records remain private.

## Setting up another department

Super-admins can use **Management → Department → New department → Service template**. Choose a profile and review the name, short code, type and colour. A duplicate code needs to be changed. Check the duty requirement and optional initial administrator before creating it. The standard Member and Command roles are created. The template leaves all Qbox job mappings empty.

Link an existing job in **Jobs** and choose the minimum grade. In **Roles**, review mappings, then use **Permissions** to check inheritance and **Sharing** to review record visibility. Clinical services use the EMS type. Corrections, dispatch and state security start as civil templates so an operator can choose which access to grant. Recheck the type before saving because types affect the defaults and the scope of private files.

When creating a role, choose **Copy a guide title** to fill its name from the matching service. Set the role's seniority and administrator flag separately. The same title picker appears when an authorised police boss edits a Qbox grade under **Ranks and pay**. It leaves pay and grade numbers unchanged. A title already used by another role or grade is disabled in the corresponding picker.

Initial seeding uses the configured job types and explicit job overrides in `config/server.lua`. A completed seed preserves local changes, including intentional deletions. The seeder keeps distinct roles for duplicate grade titles. Invalid or ambiguous grade numbers skip that job with a warning. Correct the definition and restart to retry it.

## Profiles

| Area | References |
| --- | --- |
| Police | LSPD, Del Perro, Vinewood, Blaine County, Los Santos Sheriff, Grapeseed, Paleto Bay, Greater Elysian, Highway Patrol, State Parks and FIB |
| Custody and support | Corrections, State Security, DPS, Public Safety Administration and Communications |
| Medicine and rescue | Los Santos EMS, Los Santos Fire, San Andreas First Responders, State Parks Search & Rescue, Medical Authority and Psychiatric Expanse |
| Animal care and workplace safety | Animal Care and Control, GLADGE and SLOSH |
| Justice and legal | DOJ, District Attorney, Attorney General, BAR and Public Defenders |
| Municipal | Mayor's Office and DMV |

The stock police, ambulance, judge and lawyer jobs have service suggestions. Local aliases cover BCSO, State Police, City Hall and Pillbox. A full matching service name takes precedence. Blue-Box uses `SASP` for State Police, so its guide opens Highway Patrol. The State Parks preset uses `PARKS` to avoid a collision. These defaults never rename a job.

## Sources and scope

The [ONX Wiki](https://onx.fandom.com/wiki/Home) community maintains the [department index](https://onx.fandom.com/wiki/Category:Departments) and [service list](https://onx.fandom.com/wiki/List_of_Departments). This independent guide includes both historical and current service examples. Names and prefixes are reference facts. Introductory text, report prompts and editable unit ladders are local MDT material. No named wiki personnel, histories, photographs, insignia or account data are included.

The [LSPD](https://onx.fandom.com/wiki/Los_Santos_Police_Department), [BCSO](https://onx.fandom.com/wiki/Blaine_County_Sheriff%27s_Office), [Corrections](https://onx.fandom.com/wiki/Department_of_Corrections) and [Communications](https://onx.fandom.com/wiki/Administration_Office_of_Public_Safety) references have different structures. [EMS](https://onx.fandom.com/wiki/Los_Santos_Emergency_Medical_Services) uses volunteer prefix V. [Fire](https://onx.fandom.com/wiki/Los_Santos_Fire_Department) uses 0 and includes FTI. The [Medical Authority](https://onx.fandom.com/wiki/San_Andreas_Medical_Authority) lists clinical specialties separately.

Each entry in [services.json](../web/src/lib/services.json) includes its wiki page slug. Where a page only identified posts or lacked a rank table, the guide labels positions or suggested roles. Suggested training and unit ladders are starting points. Actual access rules, salaries, employment and the decision to issue an award remain local to your server.
