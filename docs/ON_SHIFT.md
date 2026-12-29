# Watch MDT on shift

**Made with AI** for the Blue-Box MDT updates. Existing contributor credits and licences for Qbox, the UI kit, ox_lib, oxmysql, Svelte, Yjs, Tiptap and other dependencies remain with their authors.

Open **Watch MDT** with **F11** or `/mdt`. On the charcoal and amber top bar, open the hamburger **Menu** (**M**) or use **Search** (**Ctrl+K**) beside the tabs. Select a result from the dropdown to open it. To change your callsign, go to **Menu → Department → My profile** and choose **Save**.

## On shift

Select a dashboard total to see the records behind it. **Reports this week** covers the last seven days. Use **Reset** to see older reports. **Active units** opens the on-duty roster board. **Open warrants** and **Open BOLOs** clear earlier filters and show active records.

- **All departments** can use the [DPS roster and department guide](DEPARTMENTS.md) with roster access. Look up a callsign or personnel file. Filter **Dashboard → Units on duty** to check unit availability. Your active Qbox job determines which staff records you can use.
- **Police** can open [PD Command](../modules/pd/README.md) from the Dashboard or **Menu → Department**. Open an officer from the roster, choose **PD file**, and check certifications, training and roles. The **My training** reminder on your dashboard opens **My file** when an award is expiring or a trainer has left follow-up instructions.
- **Police reports** start as **Draft**. Staff with access can already read them. Editors can **Save draft**, **Publish** without approval, **Save changes** on a published report or **Revert to draft**. Only drafts can be deleted with the appropriate permission. Status never changes public visibility, sharing, category limits, access lists or seals.
- **Other departments’ reports** keep the submission and review process. An authorised reviewer can return a submission for corrections or approve another author’s work. The [report owner determines the workflow](../modules/records/README.md#report-workflow).
- **Court staff** can open filings from **Awaiting a ruling**. The originating report or case keeps its link when a case number changes. Check the docket visibility and parties before scheduling. Use **Save changes** for a move or cancellation.
- **Department administrators** can open **Menu → Department → Permissions**. Use **By role** for direct permissions or **By permission** to compare named roles. **Everyone** sets the staff baseline. Explicit denials win. Priority protects role administration only. See [department setup](DEPARTMENTS.md#setting-up-another-department).
- **Police bosses** can open **PD Command → Ranks and pay** to review existing Qbox grade titles and payments. **Hire officer** sends a nearby candidate an offer. The **Employment** action in a personnel file handles promotions, demotions and dismissal. Each action needs its own permission.
- **Report authors** can start a linked report from a vehicle or citizen. Append a department template without losing notes. Saving new wording for the first time requires template creation and editing access.
- **Civilians** use the public portal for laws, the penal code, published court records, the public docket and, with Budget enabled, the city budget.

Drag a tab to the indicated position. Pinned tabs stay together. Press **Escape** to cancel a move. Use the mouse side buttons or **Alt+Left** and **Alt+Right** to revisit open records. **MDT tools → Dock right** keeps the rest of the game visible.

## Technical references

See [Quick start](QUICKSTART.md) for build commands and [Module development](MODULES.md) for the API. The [PD Command guide](../modules/pd/README.md) covers the access checks and department setup. Individual workflow notes are in [People](../modules/people/README.md), [Records](../modules/records/README.md), [Vehicles](../modules/vehicles/README.md) and [Courts](../modules/courts/README.md).
