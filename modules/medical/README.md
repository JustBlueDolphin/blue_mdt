# Medical and intensive care

**Made with AI** applies to this MDT module. Existing framework and integration credits remain with their authors.

Medical keeps roleplay care records for the server’s fictional characters. No ICU action changes a character’s location, health, hospital bed, billing or game state.

## Shift workflow

1. On duty in a clinical department, open **Medical → Patients**. Choose a nearby character or search by name or citizen ID. Check the name and ID before opening the file.
2. In **Intensive care**, select **Admit to ICU**, enter a short reason and confirm. The file shows the current status, signer, time and reason. Care history keeps a signed entry for each change.
3. **Dashboard → Current ICU** shows the six latest visible active admissions by name and admission time. Select a name to open the file. **View all** or **Medical → ICU** shows a paged list with clinician, time and reason. The Dashboard group disappears when there are no visible admissions.
4. Open the correct file and select **Step down from ICU** to end the admission. Record the reason and confirm. The patient leaves the current lists and their signed history stays on the file. A later readmission starts a new entry.

If a colleague changes the admission or your access while a form is open, use **Review file**. Recheck the latest entry before starting a new action. **Refresh** on the board reloads the current list.

**Edit details** and **Certificate** each keep a separate draft for the clinician, patient ID and chart version. Renaming a patient preserves the draft. Older drafts identified only by a name stay separate. Check the warning switch after Restore. If the draft lacks a sharing choice, the replacement stays private until you explicitly enable sharing. Clinicians with view access can see nearby injury observations even when they cannot record treatment.

## Access

Ordinary clinicians need a current, on-duty Qbox job mapped to the active primary department of type `ems`, including departments with custom job names. A manual membership alone cannot establish service. Medical checks the acting department’s grants, the person record and the patient file. The existing MDT superadmin override remains available.

| Permission | Initial EMS role | Allows |
| --- | --- | --- |
| `medical.search` and `medical.view` | Department base | Open Medical and read accessible files |
| `medical.create` | Department base | Start a file on first open |
| `medical.icu` | Department base | View ICU status, history and current lists |
| `medical.icu_admit` | Supervisor | Admit a patient with no active stay |
| `medical.icu_stepdown` | Supervisor | End an active ICU stay |

Both decisions require ICU viewing rights and write access to that file. Explicit denials and protected records still apply. These defaults apply to fresh departments. Check direct role grants under **Department → Permissions** when enabling the module. An on-duty police or DOJ job can use separately authorised released warnings and open-case disclosures. Disclosure controls require Records and access to the case. ICU decisions, reasons and their history counts are excluded from those responses. The Dashboard never requests ICU reasons.

## Storage and checks

The medical migration `sql/002.sql` adds `blue_mdt_medical_icu`, keyed by patient file ID. Each approved transition updates the latest status and adds a signed `icu` entry to `blue_mdt_medical_entries` in one transaction. The MDT records the action in the audit log and protects the file’s revisions. The refresh event `medical.icu.changed` carries no patient data.

- `medical.icu.list` takes a page number and returns up to 12 current admissions after visibility checks.
- `medical.save` and `medical.paper` require the reviewed chart's `version`. If the chart changed, review it before editing or signing again.
- `medical.icu.admit` and `medical.icu.stepdown` take `id` (citizen ID), `version` (the current `file.icu.version`) and a reason of 3–320 characters. The ICU version is independent of the chart version. A stale or repeated transition returns `icu_changed`.
