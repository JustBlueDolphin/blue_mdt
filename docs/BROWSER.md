# Optional browser access

**Made with AI** for the Blue-Box MDT. The [in-game tablet](USAGE.md) works on its own. Browser access is off by default.

## Private staff setup

**Leave the website off if everyone uses F11.** For staff on other computers, use this mode. You do not need to buy a domain, open a public MDT port or give the website a database password. The paired site shares the tablet's records, permissions and live editors. Pairing connects to the real server.

Open [WEB_SETUP.html](WEB_SETUP.html) from the **extracted ZIP** on your computer for an offline settings builder. It cannot change the server. These are the same steps by hand.

### 1. Check the host

- Use an FXServer build with [Node 22](https://docs.fivem.net/docs/scripting-reference/resource-manifest/resource-manifest/#node_version) and a trusted machine you control. Reserve `127.0.0.1:5215` for blue_mdt. Never forward this port, expose the resource directory or publish the database.
- Install [Tailscale](https://tailscale.com/download) on the FXServer machine and staff devices. Use an up-to-date version. The server needs at least **1.92** for [Serve app capabilities](https://tailscale.com/docs/features/tailscale-serve). Serve needs to reach the same loopback interface as FXServer. If a shared game host cannot isolate it or run Serve there, keep F11 only.
- **Only Tailscale Serve may proxy requests to this listener.** The MDT trusts the local proxy to remove user-supplied identity headers. Other processes with access to this machine can reach loopback. Remove any old public proxy route first. Never use Funnel for the MDT.
- Use a dedicated private Tailscale network if possible. Require [MFA at the identity provider](https://tailscale.com/docs/multifactor-auth) and enable [device approval](https://tailscale.com/docs/features/access-control/device-management/device-approval). Choose a non-sensitive machine name such as `mdt` before enabling MagicDNS and [HTTPS](https://tailscale.com/docs/how-to/set-up-https-certificates). The certificate name appears in public transparency logs.

### 2. Allow only your staff

In Tailscale **Access controls**, replace the example email with the exact login of each authorised staff member. This example is a complete policy for a **new, dedicated network**. Apply it before inviting staff. Tag only the server machine `tag:mdt`. Staff sign in on individual, approved, untagged devices.

```json
{
  "groups": { "group:mdt-staff": ["officer@example.com"] },
  "tagOwners": { "tag:mdt": ["autogroup:admin"] },
  "acls": [],
  "grants": [{
    "src": ["group:mdt-staff"],
    "dst": ["tag:mdt"],
    "ip": ["tcp:443"],
    "app": { "justbluedolphin.github.io/cap/blue-mdt": [{ "access": "staff" }] }
  }]
}
```

On an **existing network**, back up the policy. Merge the group, tag owner and grant into the corresponding sections. Do not overwrite other services. [Grants add together](https://tailscale.com/docs/reference/syntax/grants). Review all matching rules, including the [default allow-all rule](https://tailscale.com/docs/reference/examples/acls). Restrict wider access before inviting staff. Check the policy preview for one authorised and one unauthorised user. Only staff should reach this host on TCP 443, with no additional access to other hosts or ports from this setup.

The long `justbluedolphin.github.io/cap/blue-mdt` name is a permission identifier. Keep it unchanged. The staff grant lets a person reach the pairing page. They still need an eligible character and their own code.

### 3. Set the private address

From the Tailscale **Machines** page, copy the server's full DNS name. Replace the example below with the exact HTTPS address. Use lowercase and omit the path, port and trailing slash. Remove old `blue_mdt_web*` settings, including `blue_mdt_web_offline_jobs`. Put these server-only lines **before** the existing `ensure blue_mdt` or the group that starts it in `server.cfg`.

```cfg
set blue_mdt_web tailscale
set blue_mdt_web_origin "https://mdt.example-network.ts.net"
set blue_mdt_web_port 5215
```

Restart FXServer normally so it reads `server.cfg`. Look for **Private browser listener ready on 127.0.0.1:5215** in the console before setting up Serve. This confirms only the local listener. A resource restart alone does not reread the file. If the port is busy, reserve another free local port and use it in **both** the settings and Serve commands. The example hostname is rejected until you replace it.

### 4. Connect Serve

On the FXServer machine, run `tailscale serve status` and `tailscale funnel status` first. Use a dedicated machine name with no existing route on HTTPS 443. Then run these commands as an administrator in a system terminal. Use `sudo` on Linux if required.

```sh
tailscale serve --bg --https=443 --accept-app-caps=justbluedolphin.github.io/cap/blue-mdt http://127.0.0.1:5215
tailscale serve status
```

Check that Serve shows the same HTTPS name, private to the tailnet, pointing at your MDT listener. The [Serve flag](https://tailscale.com/docs/reference/examples/serve) forwards the staff grant. If the address differs, stop the route and correct the settings before pairing.

### 5. Check it before rollout

1. With Tailscale disconnected, the website should be unreachable. A user outside the staff group must never see the pairing page. Stop the route and review the policy if either check fails.
2. An approved staff member should see the sign-in page without any records. [Pair from F11](#pair-a-browser), then check a record that character may read and one they may not.
3. Go off duty or leave FiveM. The next protected operation must fail. Private mode requires a live on-duty character even in a department that normally allows off-duty work. Sign back in with a new code after returning to duty.

### Remove access or turn it off

- When a staff member leaves, remove them from the Tailscale group, revoke lost devices and remove their Qbox and MDT access as appropriate. Use **Sign out all browsers** in game. Removing network access cannot erase information already displayed or downloaded.
- To stop the route, use the [Serve off command](https://tailscale.com/docs/reference/tailscale-cli/serve) with the same flags and port you used to start it. Confirm it is gone.

```sh
tailscale serve --bg --https=443 --accept-app-caps=justbluedolphin.github.io/cap/blue-mdt http://127.0.0.1:5215 off
tailscale serve status
```

- Replace the mode line with `set blue_mdt_web 0` and restart FXServer with the updated settings. The resource restart clears browser sessions and unused codes. F11 works without the website. Remove the route before repurposing the local port.

## Other deployment options

These use `set blue_mdt_web 1` and do not enforce the Tailscale staff check. Use the private mode above for staff on other devices. Existing `.ts.net` installations must switch to `tailscale` and add the staff grant when upgrading.

### Try it on the server computer

Add the following lines to your private `server.cfg` after the usual [dependencies](../README.md#install). If you already have `ensure blue_mdt`, add just the setting above it.

```cfg
set blue_mdt_web 1
ensure blue_mdt
```

Start or restart the resource with the settings applied. Open [http://127.0.0.1:5215](http://127.0.0.1:5215) on the **server computer**. This address points to the machine running the browser. Giving it to remote players will send them to their own computers.

Use `set blue_mdt_web_port 5216` before startup to choose a different free port. The listener binds only to `127.0.0.1`. Opening a firewall port does not make it a public site.

### Existing public HTTPS deployments

This exposes the sign-in page to anyone who can reach the proxy. Limit access at the proxy and keep the dedicated hostname separate from the game and administration interfaces.

1. Point a dedicated hostname at your reverse proxy. Replace `mdt.example.com` in both examples with the same real hostname. Avoid a shared site or a subdirectory.
2. Run the reverse proxy on the FXServer host. Keep the internal MDT port private. For example, a [Caddy reverse proxy](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy) can use this Caddyfile.

```caddyfile
mdt.example.com {
    reverse_proxy 127.0.0.1:5215
}
```

3. Check [Caddy's HTTPS requirements](https://caddyserver.com/docs/automatic-https). Use a trusted certificate, preserve the public Host and Origin headers, bypass caching for the whole site and allow requests long enough for live updates and image uploads. Allow a request body of at least 4 MiB if staff will upload photos. Keep cookies, request bodies, pairing codes and the `X-MDT-Desk` header out of logs.
4. Put these settings before the resource starts. The origin must match what staff type exactly, including any nonstandard port. Omit the trailing slash and any path.

```cfg
set blue_mdt_web 1
set blue_mdt_web_port 5215
set blue_mdt_web_origin "https://mdt.example.com"
ensure blue_mdt
```

5. Apply the settings, restart the resource and sign in from a second computer over HTTPS. Check that a department member sees only their permitted work. Try a staff member without the relevant role to confirm private records stay restricted.

A public origin enables secure cookies and rejects other hosts. Once configured, use that origin for the browser, even on the server computer. The proxy should forward to the loopback address over HTTP. There is no need to publish a resource directory or expose the database.

## Pair a browser

1. Choose your Qbox character, go on duty and open **F11** or `/mdt`. Read any required notices.
2. Open **MDT tools → Browser access** in the top bar. Open the displayed address and choose **Get pairing code**.
3. Enter the 12 characters on the sign-in page. Spaces and hyphens are optional. The code works once for two minutes. Generating another one invalidates the previous one. Keep it private.
4. Check the character shown in **My profile**. Open a report, roster or file as usual. Your character's permissions, explicit denials, sealed records and blocking notices still apply. Browser sessions do not inherit the in-game super-admin override.
5. Use **MDT tools → Sign out** when done. On a lost or shared device, choose **Browser access → Sign out all browsers** in game to end all browser sessions for that character and cancel outstanding codes. This leaves F11 open.

Use one active tab per browser profile. Reloading restores the selected character while the session is valid. A newer selection takes over from an older tab. Each session expires after 30 minutes of inactivity or eight hours in total. A resource restart cancels every session and unused code. Browser recovery drafts stay in the current tab and are cleared on sign-out. Wait for your changes to save before closing the tab.

## Decide who can keep working after disconnecting

**Skip this for Tailscale.** Private mode refuses to start with an offline job list. In standard mode the paired character must, by default, stay connected to FiveM and meet the department's normal duty requirements. Losing access closes the browser session. Pairing always starts in game.

If your server permits staff to finish paperwork after leaving FiveM, explicitly list the **Qbox primary job names** before starting the resource. For example, this allows police and ambulance desk work.

```cfg
set blue_mdt_web_offline_jobs "police,ambulance"
```

This setting lets an existing session continue on the saved job with its current department eligibility and applicable roles. A job-scoped role applies only to its qualifying job. It allows that job's desk access while disconnected, including in departments that normally require duty. It does not put a player on duty. Reconnecting restores live job and duty checks. Leave this list empty to require a connected player.

Use FiveM for duty status, live dispatch, nearby people, traffic-stop shortcuts, hiring offers, inventory checks, impounding and releasing vehicles, processing sentences, collecting fines and sending people to jail. Some personnel and clinical pages also require a live on-duty job. The public civilian portal remains in game.

## Drop a photo into a record

Configure [Arkser photo storage](QUICKSTART.md#optional-arkser-photo-storage). The website can upload files without a screenshot resource. The in-game camera still uses `screencapture`.

1. Open an editable mugshot, employee photo, evidence gallery, case attachment or court attachment.
2. Drop one image onto the outlined field, choose **Choose image**, or focus the field's controls and paste a screenshot.
3. Check the preview. **Cancel** keeps the existing image. **Upload image** sends the file to the MDT server, which checks the format and your permission before contacting [Arkser](https://arkser.com/docs/guides/uploading-files/images). Finish saving the enclosing form if it has its own Save button.

Use a still JPEG, PNG or WebP up to 4 MiB, 8,192 pixels per side and 32 million pixels in total. The configured size limit may be lower. The service sends the file as supplied. Remove sensitive metadata before uploading. Anyone who has a public CDN link may see its image. Removing a link from the MDT does not delete the file from storage.

The server keeps the Arkser token private. If the provider is unavailable, use **Paste link** with an approved HTTPS host. For the in-game camera, continue using **Take photo**.

## Troubleshooting and shutdown

| Symptom | Check |
| --- | --- |
| No Browser access in MDT tools | Check the start log, web setting, port availability, department membership and that this is the in-game staff tablet. |
| No connection in private mode | Check Tailscale is connected, the device is approved, the server alone carries the tag, and Serve lists the correct machine, address and port. |
| Forbidden page in private mode | Verify the signed-in user, staff group, grant and Serve flag. Check both permission identifiers match and the server runs Tailscale 1.92 or later. Keep the staff check enabled while troubleshooting. |
| Refused or forbidden page in standard mode | Use the exact configured origin. Check the reverse proxy's Host header and HTTPS settings. Opening the built HTML file directly cannot connect to the MDT. |
| Code rejected | Generate a fresh code on the right character. Check the character is still authorised and that you are connecting to the right server. |
| Sign-in works but a button is missing | Check the active job, permissions, loaded modules and which actions require FiveM. |
| Photo rejected | Check the file type, dimensions, size, upload cooldown, proxy limit, server token and allowed CDN host. |
| Sign-out could not be confirmed | Use **Sign out all browsers** in game once the server is reachable. |

For shutdown, [remove the route and disable the website](#remove-access-or-turn-it-off). No web account data needs to be migrated or deleted.
