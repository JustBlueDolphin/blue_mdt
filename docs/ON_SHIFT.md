# Blue-Box MDT

**Made with AI** for the Blue-Box MDT updates. Existing contributor credits and licences for Qbox, the UI kit, ox_lib, oxmysql, Svelte, Yjs, Tiptap and other dependencies remain with their authors.

Open the tablet with **F11** or `/mdt`. Use **Menu** or **M** to browse sections. The role and department shown in the tablet determine which actions are available.

## On shift

- **All departments** can use the [DPS roster and department guide](DEPARTMENTS.md) with roster access. Look up a callsign or title, check duty status and open the appropriate file. Use **PD Command** or **Department training → Guide** to draft a qualification. The active job determines which personnel records are available.

- **Police** can open [PD Command](../modules/pd/README.md) from the Dashboard or **Menu → Department**. Open an officer from the roster, choose **PD file**, and check certifications, training and roles. The **My training** reminder on your dashboard opens **My file** when an award is expiring or a trainer has left follow-up instructions.
- **Supervisors** can review submitted reports from the dashboard, return a report with instructions or approve it. Open a vehicle or a citizen to start a linked report. The dashboard asks before opening a warrant. A citizen's open warrants appear first, and any released medical alert sits under Identity.
- **Court staff** can open filings from **Awaiting a ruling**. The originating report or case keeps its link when a case number changes. Check the docket visibility and parties before scheduling. Use **Save changes** for a move or cancellation.
- **Department administrators** can go directly to **Menu → Department → Permissions** or use **Management → Permissions**. Use **By role** to configure a rank or **By permission** to compare roles. **Review changes** shows the direct edits and their effects on other roles. An explicit denial overrides inherited grants.
- **Police bosses** can open **PD Command → Ranks and pay** to review existing Qbox grade titles and payments. **Hire officer** sends a nearby candidate an offer. The **Employment** action in a personnel file handles promotions, demotions and dismissal. Each action needs its own permission.
- **Report authors** can start with a department suggestion, then append it without discarding existing notes. Supervisors can save their own wording for the department. The first save requires template creation and editing access.
- **Civilians** use the public portal for laws, the penal code, published court records, the public docket and, with Budget enabled, the city budget.

Drag tabs by their titles to reorder them. The blue marker shows the drop position. Pinned tabs stay together. Press Escape to cancel a move. Use the mouse side buttons or Alt and the left or right arrow to revisit open records. Dock right keeps the rest of the screen visible.

## Technical references

See [Quick start](QUICKSTART.md) for build commands and [Module development](MODULES.md) for the API. The [PD Command guide](../modules/pd/README.md) covers the access checks and department setup. Individual workflow notes are in [People](../modules/people/README.md), [Records](../modules/records/README.md), [Vehicles](../modules/vehicles/README.md) and [Courts](../modules/courts/README.md).
