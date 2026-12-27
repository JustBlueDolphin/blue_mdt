# Department guide

**Made with AI** for the Blue-Box MDT.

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

The guide includes 32 optional profiles. Choose a service to see suggested job titles, callsign prefixes and training requirements.

| Area | Examples |
| --- | --- |
| Police | City patrol, county sheriff, highway patrol, park rangers and investigations |
| Custody and support | Corrections, security, public safety administration and dispatch |
| Medicine and rescue | Ambulance, fire, search and rescue, hospital and mental health services |
| Animal care and workplace safety | Animal control, animal handling and workplace inspections |
| Justice and legal | Courts, prosecution, bar administration and public defence |
| Municipal | City administration and vehicle registration |

The guide matches a department by its full name first, then by short code, alias or job. The stock police, ambulance, judge and lawyer jobs have matching profiles. For example, `SASP` opens Highway Patrol and `PARKS` opens State Parks.

Selecting a profile leaves existing jobs, pay, permissions and staff records unchanged. Review each suggested rank and qualification against your department’s rules before saving it.
