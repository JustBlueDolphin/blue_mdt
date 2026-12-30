# Pair the MDT with Dispatch

**Made with AI** for Blue-Box. Existing map, framework and UI credits remain with their respective projects.

The in-game MDT works on its own. Pair **blue_mdt 0.5.0** with **blue_dispatch 2.1.0** to use the live map and shared call workflow. No external website, account or additional radar resource is needed.

## Setup

Back up your resource folders and database. Install both release ZIPs with the original resource names. Keep the prebuilt `web/build` directories and the MDT's `server/dist`. Use OneSync and follow the [normal installation steps](QUICKSTART.md). For example, keep these resources in this relative order, skipping entries already started by your server.

```cfg
ensure oxmysql
ensure ox_lib
ensure qbx_core
ensure qbx_vehicles
ensure blue_mdt
ensure blue_dispatch
```

Keep `cad` in [config/modules.lua](../config/modules.lua). Leave the separate built-in `dispatch` module disabled. On upgrade, merge your settings into the supplied files and check startup for migration errors. Migration 006 adds a unique shared-call key to the reports table. It leaves earlier records unchanged.

## Choose how they work together

Use `dispatchIntegration` in [config/server.lua](../config/server.lua) and `mdt` in the Dispatch resource's `shared/config.lua`. Restart changed resources, then reopen the tablet. Both sides must allow each shared link.

| Setting | Behaviour |
| --- | --- |
| `enabled` | Set to `false` to disconnect the pair. Keep Dispatch permissions on `'local'` for standalone operation. |
| `liveBoard` | Show on-duty calls, assignments and map positions. Dispatch's **Map units** setting controls unit locations. |
| `reports`, `syncUpdates` | Link reports to calls. Turn off just `syncUpdates` to omit the log. |
| `shareReports` | MDT only. Defaults to one shared report per call. Set to `false` for one per author per call. |
| `shortcuts` | Open vehicle and person pages from Dispatch. |
| `medical`, `beds` | Independently enable treatment links and bed information. Full occupancy requires the ambulance integration. |
| `callsigns`, `status` | Use MDT callsigns and synchronise duty status. |
| `bulletins`, `plateFlags` | Supply eligible BOLOs and registered-owner flags independently. |
| `stockVehicles` | MDT only. Allow clean Qbox vehicle checks without a VIN registry. |

### Share role permissions

By default Dispatch handles its own access and supervisor grade. To switch to MDT roles, first open **Management → Permissions** for each department and confirm the working job is mapped to it. Set `cad.view` for responders and `cad.assign` for staff who should assign or split units, move or merge calls and broadcast. The new grants seed to the base and Supervisor roles of standard police and EMS departments respectively. Check custom, dispatcher and converted roles manually.

Keep `dispatchIntegration.permissions = true` in the MDT. Set `mdt.permissions = 'required'` in Dispatch only after granting access. This mode requires an on-duty, eligible Qbox job and the grants in the current primary department. Dispatch pauses access if the MDT or its policy is unavailable. The server administration ACEs stay separate. Return to `'local'` to use Dispatch independently.

## Work a call

1. On duty, open **F11 → Dispatch → Live dispatch**. Select a call or unit to see assignments. The view refreshes every three seconds while active. Dispatch supplies local map tiles and the tablet has a schematic fallback. Use `/cad` to change assignments.
2. Choose **Call details → Start report**, or use **Open MDT report** from Dispatch. The next authorised officer can open the same report. If earlier versions created several reports, the oldest surviving one is used. Sealed or private reports keep their existing access rules.
3. Visible responders join editable internal drafts as officers reopen or refresh the report. Earlier responders stay on it. Published and protected reports keep their existing participants. The 40-person cap still applies.
4. **Dispatch updates** shows the latest 100 log entries, newest first, while you have both report and call access. It refreshes every ten seconds on the active report tab until closure. The log stays in Dispatch and never changes the narrative. Medical handovers appear as a generic transport update.
5. For an eligible EMS or hospital call, choose **Medical** and confirm the patient before recording treatment.

## Stock vehicles and radar

With `qbx_vehicles` running, look up the exact plate and use **New BOLO**. [Stock BOLOs](../modules/vehicles/README.md) follow the Qbox vehicle ID through plate changes. The reader can flag an active vehicle BOLO, an open unexpired arrest warrant or an explicitly missing driver licence on the registered owner. Confirm the driver separately. A person BOLO appears on the Wanted board without requiring a vehicle.

Duplicate plates, hidden records and unavailable registries can prevent a match. Stock mode requires no installed VIN resource or historical VIN registry. VIN history, stolen status and VIN inspection require the compatible provider. Avoid removing a registry to switch modes.

Radar runs inside **blue_dispatch**. Enable **/dispatchadmin → Operations → Plate reader**, go on duty as police and sit in the front of a class 18 emergency vehicle. Press `[` to toggle scanning and `]` to hold or release both rows. Hold **J** for the displayed hit action.

## Integrate another resource

The server exports `exports.blue_mdt:ActiveBolos()` and `exports.blue_mdt:PlateFlags(plate)` provide the filtered bulletin list and plate result. Keep lookups on the server. A disabled feed returns an empty result. Handle unavailable lookups separately from a verified clear result. For calls, scoped reader access and the optional plate-hit event, see [Dispatch pairing](https://github.com/JustBlueDolphin/blue_dispatch/blob/main/docs/PAIRING.md).
