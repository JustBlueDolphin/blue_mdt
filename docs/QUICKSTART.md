# Running blue_mdt on Qbox

**Made with AI** for the Blue-Box MDT. See [third-party notices](../THIRD_PARTY_NOTICES.md) for the work of other contributors.

1. Back up your database. Put the extracted `blue_mdt` folder in your resources directory, keeping the folder name.
2. Enable OneSync. Start `oxmysql`, `ox_lib` (3.30.0 or later) and `qbx_core` before `blue_mdt`. If your ox_lib download includes `cfxlua-require`, keep that resource and start it before `ox_lib`. Use `qbx_management` to enable the hire confirmation dialog.
3. Review [server settings](../config/server.lua) and [enabled modules](../config/modules.lua). Grant the `blue_mdt.admin` ACE only to trusted administrators. It grants access to sealed records. The stock profile contains no named administrators.
4. Add `ensure blue_mdt` after its dependencies in your server configuration. The first start applies the included SQL migrations. Check startup output and verify seeded departments, roles and permissions.
5. Select your service job, go on duty and open the tablet with **F11** or `/mdt`. See [How to use it](USAGE.md), [On shift](ON_SHIFT.md) and [PD Command](../modules/pd/README.md).

## Example start order

Keep the existing Qbox start order and database connection. Add the MDT after the dependency groups that already start on your server. Each resource should start only once. The following example shows the relative order on an individual-resource setup.

```cfg
ensure oxmysql
# Uncomment if your ox_lib package supplies this dependency
# ensure cfxlua-require
ensure ox_lib
ensure qbx_core
ensure qbx_vehicles
ensure qbx_management
ensure blue_mdt
```

Use your existing trusted ACE principal for setup. The following example gives every member of `group.admin` full MDT administration. Use a narrower principal if that group includes anyone who should not read sealed material.

```cfg
add_ace group.admin blue_mdt.admin allow
```

The standard key binding works with ox_lib alone. If available, start `blue_keybinds` first for grouped mappings. Stock Qbox can look up a registered plate using `qbx_vehicles` when there is no VIN registry or VIN history. A missing, stopped or unresponsive existing registry is never substituted with a less restricted one. The budget module requires `blue_city`. Budget and Dispatch start disabled. The VIN registry, garage, loan and vehicle security panels rely on their matching Blue resources. Missing providers keep related actions unavailable. People search can use the phone number from character information without a SIM table. See [Feature coverage](FEATURES.md).

### Optional Arkser photo storage

**Paste link** works without a storage account. The server accepts HTTPS image links from the exact hosts in `imageHosts` in [config/server.lua](../config/server.lua).

To enable **Take photo**, install [screencapture](https://github.com/itschip/screencapture) and create an [Arkser workspace token](https://arkser.com/docs/quickstart) with the **Images** or **Media** scope. Put the token in your private server configuration. Use server-only `set` and keep the token out of `setr`, `sets`, client files and Git. Start each resource once, in this order.

```cfg
set blue_mdt_arkser_key "YOUR_PRIVATE_ARKSER_TOKEN"
ensure screencapture
ensure blue_mdt
```

**Upgrading from FiveManage** — [Arkser supports existing keys and files](https://arkser.com/blog/fivemanage-is-now-arkser). You can keep `blue_mdt_fivemanage_key`. A nonempty `blue_mdt_arkser_key` takes priority. If you maintain a local configuration, merge the new `upload` and `imageHosts` settings. Keep both `files.arksercdn.com` and `r2.fivemanage.com` for existing links. For a custom CDN, set `upload.imageHost` and add its exact hostname to `imageHosts`.

Restart the resource after configuration. On a test character, open **My profile → Take photo**, wait for the preview, then reopen the profile. If the button is missing, check the character's edit permission, the capture resource and the server-only variable. For HTTP 401 or 403, check the token and its scope.

The server sends the screenshot to [Arkser's image API](https://arkser.com/docs/guides/uploading-files/images) and stores the returned URL. Anyone with a public image link can view the file outside the MDT. Removing a link from a record leaves the file in Arkser. Use your workspace to manage retention.

## First administrator

The stock configuration reads existing jobs with the types `leo`, `ems`, `doj` and `gov`. It recognises `judge` and `lawyer` by name. A job with a different type can be mapped in the configuration before first start or through **Management → Department → Department jobs**. Use the trusted ACE account for setup. A job grade marked `isboss` does not grant MDT administration.

Qualifying employees receive the automatic base role in a fresh department. In **Management → Roles**, assign **Supervisor** or **Command** to named people. Command grants department administrator access. Review the [permissions and assignments guide](../modules/management/README.md#management-and-permissions) before granting access. Only a server super-admin can select or change the automatic role. A manually created department can also have a first administrator before any job is linked. That optional grant is unrestricted until removed.

See the [department guide](DEPARTMENTS.md) for additional templates and the [police management guide](../modules/pd/README.md) for payroll and access rules.

The tablet can rename existing police grades and change the amount Qbox pays each paycheck. It keeps the grade numbers, flags and Qbox files intact. Review payroll changes before saving. If removing the resource, restore any overrides first.

## Verify the install

1. Confirm that startup reaches the ready message and that the included migrations finished. No manual SQL import is needed. Leave the default module list intact for a first test.
2. Open **Roster** as a service member, then check **Management → Department** as an administrator. Verify minimum grades, the automatic role, individual assignments and the intended sharing rules. Keep **Permissions → Everyone** empty until you have tested department access.
3. Create a test report in your staging database. Confirm a role with read-only access can see it and a different service without sharing cannot. Check **Permissions → Categories** before granting additional actions. On a police report, check **Save draft**, **Publish** and **Revert to draft**. All three preserve record visibility. For other departments, check the usual submit and approval flow.
4. Use **Applications → Manage forms** to publish a test form. Open `/law applications` as an eligible civilian. Check the receipt and reviewer feedback. A form restricted to a staff job or role should be absent for other applicants.
5. If the menu is missing, check the server log, folder name, ACE or job mapping and duty state. If only one button is missing, review its permission or the companion resource.

## Updating an existing server

1. Have staff save their work and close the MDT. Back up the database, resource and settings together, then run `stop blue_mdt` in the server console.
2. If you previously enabled browser access, remove only the route dedicated to the MDT from Tailscale Serve or your reverse proxy. Retire any dedicated port forwarding or firewall rule. Remove the old `blue_mdt_web*` settings from your server configuration. This version has no web listener or pairing service.
3. Move the old folder outside `resources` and install the new `blue_mdt` folder in its place. A clean replacement removes obsolete scripts. Keep `web/build` inside the resource for the FiveM tablet. Do not serve this folder as a website.
4. Reapply your local settings, including module choices and job mappings, to the new configuration. Omit the former `web` section. Keep personal IDs, upload tokens and database settings private.
5. Run `ensure blue_mdt`, check the migration messages and open **F11** or `/mdt` on duty. Completed department seeds preserve local edits. Removing browser access requires no data reset.

### Upgrade and check access

Upgrading from v0.5.0 to v0.5.1 requires no database changes. Keep the new manifest and client files together. Check that **F11** opens the tablet once while on duty. If you use `blue_keybinds`, start it before `blue_mdt` and check the grouped entry in FiveM’s key bindings.

Back up the database and replace the complete resource while it is stopped. Keep your own configuration.
Version 0.5.0 automatically adds a nullable unique key to the reports table in migration 006. Existing records stay intact. Keep the new `cad` entry and merge your settings into the shipped config files. Review [Dispatch switches and role grants](DISPATCH.md) before enabling shared permissions. Restore the resource and database together if you roll back.

When upgrading from before 0.4.1, the first start adds revision tracking to reports and bills and a registration link to reports. Update the tablet
and Lua files together. An older tablet cannot send the required revisions.

Check **Where fines go** before collecting new fines. A blank destination removes the payment. Choose **City court collections**
explicitly if you use the city integration. Reconcile older failed impounds with the garage and check failed jail
applications against prison records before retrying. Open the in-game court docket to review new hearing notices.

The first startup converts older departments one at a time. Existing roles retain their IDs. The migration copies inherited rules onto each role and turns qualifying grade assignments into individual roles scoped to the matching jobs. Existing unrestricted assignments stay unrestricted. Old record restrictions retain their previous thresholds. **Converted departments receive no automatic base role.** Review a multi-job employee, a department administrator and an ordinary member before opening access. Select a base role for future employees if needed.

**Use PD Command → Personnel → Employment** for promotions, dismissals and rehiring. With `qbx:setjob_replaces` enabled, `/setjob` can remove and re-add the same job. Removal expires its individual roles. When ending one of several jobs, choose that job under **Remove assignment from** to keep access for the others.

Stock Qbox can omit events for offline characters. The MDT also checks at startup and every five seconds while running. If you use another resource, remove scoped roles first. An offline removal and rehire between checks or while the MDT is stopped can leave the same employment row and restore old access.

For rollback, restore the matching resource and database backup together.

## Rebuild the editable source

The ZIP already includes both builds. To change the interface or live documents, use Node.js 22.12+ and npm in the extracted `blue_mdt/web` directory.

```sh
npm ci
npm run build
```

The build reads the local kit in `web/ui/kit` and replaces `web/build` and `server/dist/collab.js`. Restart the resource after deploying both outputs. The manifest serves only the built interface and required Lua files to players. See [the module API](MODULES.md) for the server and NUI interfaces.

To check the source offline, run `npm test` in `web` for the dispatch board tests. From the resource root, run `lua5.4 web/test/keybinds.lua` for grouped controls and the ox_lib fallback.
