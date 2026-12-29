# Optional browser access

**Made with AI** for the Blue-Box MDT. The [in-game tablet](USAGE.md) works on its own. Browser access is off by default.

## Choose how to run the MDT

| Where staff work | What the server needs |
| --- | --- |
| In FiveM only | Leave the web option off. F11 and `/mdt` work without a web listener, a domain or an upload provider. |
| A browser on the server computer | Enable the loopback address below. |
| Staff browsers on other computers | Enable the listener and put an HTTPS reverse proxy on the same host. Use a dedicated hostname. |

The resource serves the bundled interface through the [FXServer Node.js runtime](https://docs.fivem.net/docs/scripting-reference/resource-manifest/resource-manifest/#node_version). Use a current FXServer artifact with Node 22 support. The paired site and FiveM share records, permissions and live editors. Pairing connects to the real server.

## Try it on the server computer

Add the following lines to your private `server.cfg` after the usual [dependencies](../README.md#install). If you already have `ensure blue_mdt`, add just the setting above it.

```cfg
set blue_mdt_web 1
ensure blue_mdt
```

Start or restart the resource with the settings applied. Open [http://127.0.0.1:5215](http://127.0.0.1:5215) on the **server computer**. This address points to the machine running the browser. Giving it to remote players will send them to their own computers.

Use `set blue_mdt_web_port 5216` before startup to choose a different free port. The listener binds only to `127.0.0.1`. Opening a firewall port does not make it a public site.

## Give staff an HTTPS address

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

By default the paired character must stay connected to FiveM and meet the department's normal duty requirements. Losing access closes the browser session. Pairing always starts in game.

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
| Refused or forbidden page | Use the exact configured origin. Check the reverse proxy's Host header and HTTPS settings. Opening the built HTML file directly cannot connect to the MDT. |
| Code rejected | Generate a fresh code on the right character. Check the character is still authorised and that you are connecting to the right server. |
| Sign-in works but a button is missing | Check the active job, permissions, loaded modules and which actions require FiveM. |
| Photo rejected | Check the file type, dimensions, size, upload cooldown, proxy limit, server token and allowed CDN host. |
| Sign-out could not be confirmed | Use **Sign out all browsers** in game once the server is reachable. |

To disable the website, apply `set blue_mdt_web 0` and restart the resource. Remove the proxy route if you no longer need it. No web account data needs to be migrated or deleted.
