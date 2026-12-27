# PD Command and department training

**Made with AI** for Blue-Box.

Police use **PD Command**. EMS, Justice, civil services and legal defence use **Department training**. Both keep training, qualifications and individual MDT roles together. Sign on with the department's Qbox job to work with its personnel files. The combined Department of Public Safety roster helps you find staff across departments. Choosing a department in the roster leaves your active job and training access unchanged.

## Set up a department

1. In **Roles**, check which ranks and job grades belong to this department. Open **Menu → Department → Permissions** and check **PD Management** for police or **Department training** for other services.
2. In **Certifications**, choose **New certification**. Give it a unique name, requirements and validity in days. Use 0 for a permanent award or 1 to 3,650 for a time limit. Enable **Use unit ranks** to create a ranked unit. Each non-police department starts with an empty catalogue. An EMS chief could add a rescue team with Trainee, Paramedic and Rescue lead ranks. Only police get the four starter units below.
3. Under **Personnel**, find a staff member by name, callsign, citizen ID or rank. Choose **Issue certification**, check the term and add optional notes. Click a count in the catalogue to find holders, awards due within 30 days or expired awards.
4. Use **Log training** for a pass, attendance or a follow-up. Write what happened and what to do next. The trainee can use **Dashboard → My training → My file** to read the instructions. Only that person's counts appear on their dashboard. An authorised trainer can choose **Complete** and record the result. The original entry stays in history.
5. **Assign role** gives a lower-ranked member a separate MDT role. **Remove role** removes the individual assignment. A role granted by a job grade remains while that grade qualifies. Use **Employment** to change the officer's Qbox grade. A certification does not grant department permissions by itself.

**Due in 30 days** and **Expired** count awards. **Follow-ups** counts unfinished training entries. One person can contribute several entries to a queue and appears once in its directory. Renewing a due award preserves the remaining days. Renewing after expiry starts a fresh term. Editing the catalogue leaves existing expiry dates intact. Archiving stops new issues and renewals. A revocation requires a reason. Restore an archived entry before reissuing it.

## Police employment

Sign on with the police job you intend to manage. **PD Command** reads its grade names directly from Qbox. Each decision requires a reason of 3 to 500 characters. The department audit records the manager, officer, job, old and new grade and reason.

- **Hire officer** lists eligible people within 10 metres in your routing bucket. Choose a candidate and **Send offer**. The candidate has 45 seconds to accept the [Qbox hiring prompt](https://github.com/Qbox-project/qbx_management/blob/main/client/main.lua#L423-L431). They join at grade 0. A previously unemployed recruit gets the police job selected if they are still available. People with another active job keep it and can select the police job when they go on duty. A full job list blocks the hire and preserves every existing job.
- **Employment** shows the officer's current department grade and available choices. Select a grade, then confirm **Promote officer** or **Demote officer**. These changes work for offline staff too. You can only change officers below your Qbox grade and MDT rank. The new grade must remain below both limits.
- **Dismiss officer** removes the current police job. Review and remove any individual department roles first. Check the officer and job, give a reason, tick the confirmation and choose **Confirm dismissal**. Qbox makes a dismissed officer unemployed if this was their active job. Other jobs stay on file. Training history and awards remain with the department. Review or revoke any qualifications that should no longer apply before dismissal.

The server checks the live job, the officer's visible record and the expected grade before saving. If another supervisor has already changed a grade, reload the file and review the latest decision. For a hire, the server checks the candidate's identity, location and employment again after consent.

For online officers, a promotion or demotion preserves duty on the active police job. If Qbox cannot confirm the original duty status, the MDT records that warning and asks the manager to verify it with the officer. The grade is already saved. A rank change on a secondary job leaves the active job alone.

### Set up employment controls

**Permissions → PD Management** provides separate grants for hiring, changing ranks and dismissal. These three permissions start with department administrators. An on-duty supervisor needs both the MDT permission and the corresponding job authority. With stock Qbox, the active job must have `isboss`. When `blue_business` is running, the server checks its matching grant for each action.

| Action | MDT permission | Optional business integration |
| --- | --- | --- |
| Hire officers | `pd.hire` | `staff.hire` |
| Change police ranks | `pd.grade` | `staff.grade` |
| Dismiss officers | `pd.fire` | `staff.fire` |

Start `qbx_management` to accept hiring offers. The police job must have a non-boss grade 0 mapped into the department. Departments whose minimum grade is higher can still manage existing officers. Employment uses [Qbox job exports](https://docs.qbox.re/resources/qbx_core/exports/server#addplayertojob). You do not need `blue_business` on a stock server.

## Ranks and pay

An on-duty police boss can open **PD Command → Ranks and pay** with `pd.pay`. If Blue Business is running, `business.wages` must also allow the change. Jobs with a separate business payroll and jobs shared by multiple departments are excluded. Ordinary bosses can edit lower grades without protected boss, bank or equal-or-higher access roles. An MDT super-admin still needs the active police job and payroll authority.

Choose a grade, edit its title and whole-dollar amount per Qbox paycheck, give a reason and choose **Review change → Save grade**. The default maximum is $10,000 per paycheck in `config/server.lua`. Zero is allowed. The new title appears on the roster and employment screen. The access role keeps its name and grants. Qbox handles the pay interval and payment. No additional paycheck loop is installed.

The MDT keeps the existing grade numbers and flags. It calls Qbox's [runtime grade export](https://github.com/Qbox-project/qbx_core/blob/main/server/groups.lua) with file writes disabled, verifies the result and stores overrides in `blue_mdt_pd_pay` from migration 004. A restart reapplies compatible overrides. A grade edited outside the MDT can produce a conflict. Reload and check its current details before clearing the override. A conflicting reset keeps the external values. Otherwise **Restore Qbox default → Clear override** returns the grade to its recorded starting values. Clear overrides before removing the resource or changing the associated job.

## Police units

Open **Certifications → Add member** on the unit, find a lower-ranked officer and choose a starting rank. The initial selection is Trainee. Select **View roster** to see the unit in seniority order or select a rank to see just that level. The directory can search the unit rank as well as name, callsign, police rank and citizen ID.

| Unit | Entry | Qualified | Senior | Supervisor | Lead |
| --- | --- | --- | --- | --- | --- |
| Speed | Trainee | Speed Officer | Senior Speed Officer | Speed Supervisor | Head of Speed |
| FTO | Trainee | Field Training Officer | Senior FTO | FTO Supervisor | Head of FTO |
| SWAT | Trainee | Operator | Senior Operator | Team Leader | SWAT Commander |
| Detective | Trainee | Detective | Senior Detective | Detective Supervisor | Head of Detectives |

Each unit has its own ranks. The same officer can run FTO and be a SWAT trainee. In the officer's file, choose **Change rank** and confirm **Promote** or **Demote**. This keeps the expiry date and department role. The history records both titles as they stood at the time. Renew expired certifications before changing rank.

Command staff with both **Certify officers** and **Manage PD certifications** appoint leads. A current lead with **Certify officers** can manage lower ranks in that unit only. The usual department seniority and visibility rules still apply. Revoked or expired leads lose that authority immediately. The catalogue shows only visible current leads. Roster counts include expired members for renewal.

Use **Edit** to rename titles. New units can have 2 to 10 ranks, each up to 40 characters. While anyone holds an award, including an expired award, the number of levels stays fixed to protect assignments. A previous award without ranks remains valid.

## Permissions

The server applies these defaults once per permission and department. A department can configure its own ranks and grants. Use **Review changes** before **Save changes**. Higher ranks inherit from lower ranks, and an explicit denial wins.

| Police | EMS, Justice, civil and legal defence | Default minimum rank | What it allows |
| --- | --- | --- | --- |
| `pd.view` | `staff.view` | 0 | Open the department directory, see certification status and read your own history and follow-ups. |
| `pd.certify` | `staff.certify` | 2 | Issue, renew or revoke an award for a lower-ranked member. |
| `pd.train` | `staff.train` | 2 | Read training history and log or complete training for lower-ranked staff. |
| `pd.manage` | `staff.manage` | 3 | Maintain the catalogue and review personnel history. |

The server requires an active primary membership tied to the current on-duty Qbox job, plus the applicable view permission, `roster.view` and `officers.view` in that department. An unrelated role, shared record or manual role alone cannot open training files. Even a super-admin needs the on-duty job. A subject must be employed in that department and visible through the officer record. Offline staff are included. Sealed files require the appropriate officer access.

Catalogues and training histories belong to a department and its service type. Changing a department's type leaves existing records private to the previous type. Restoring the original type restores access to its records for eligible staff. After a type change, review the department's grants because existing permissions retain their saved settings.

The trainee, trainers and catalogue managers can see training and certification notes. Ordinary colleagues see certification status and roles. You cannot certify or train yourself, a peer or a superior. The existing Management service handles individual role changes and enforces its own checks. It requires `management.view` and the relevant `roles.assign`, `roles.manage` or `permissions.manage` grant. Role and permission edits are separate from training history.

## Implementation

- The `pd` module uses the existing `roster` and `officer` modules. Role shortcuts also use `management`. It relies on the MDT actor, permission, membership, department, unit, lock, officer visibility, audit and event services.
- `sql/001.sql` creates `blue_mdt_pd_catalog` and the append-only `blue_mdt_pd_events` history. `sql/002.sql` adds the rank ladder and historical titles. `sql/003.sql` marks existing rows as police and separates services. The resource applies migrations on startup. Each police department gets the four definitions from `specialties.json` on first use. Existing names win conflicts. A marker in `blue_mdt_meta` preserves custom names and archives through restarts. No staff assignments are seeded.
- Police callbacks use the `pd.` prefix. Other services use `pd.staff.`. Both offer `overview`, `file` and `mine` reads. The last one accepts no subject and only counts the signed-in person's open follow-ups and expiring or expired awards. Writes are `catalog.save`, `certificate`, `training` and `complete`. Each request names the primary department. The server checks the job again before committing. Catalogue and award versions prevent an old form applying changes to a newer record. Training submissions use a request ID and completion is unique per follow-up.
- `pd.changed` and `pd.staff.changed` tell eligible viewers which department to refresh. They contain no notes or staff names. The general audit records the action. Personal notes stay in the personnel history. Private entry forms do not use local draft storage.
- The police-only read `pd.employment` returns the current job and eligible grades. It loads nearby candidates only on an explicit request. `pd.hire`, `pd.grade` and `pd.fire` use Qbox for changes and refresh the personnel and public safety rosters. The server never edits employment tables directly.
- No new record type, collaborative document, export, console command or public route is introduced. The file links to the existing officer record.
