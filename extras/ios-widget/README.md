# Insomnia iPhone widget

See how much time is left without opening your Mac. The open eye means the session is active. The closed eye means it’s off.

- Tap the countdown to refresh. **−** at bottom left and **+** at bottom right adjust the session by one hour.
- Wi-Fi and Personal Hotspot have distinct icons. The battery toggles Low Power Mode on battery power; the leaf marks when it is enabled.
- Cleanup shows **?** before running, then a temporary **✓** after it succeeds.

The Mac connects to your own Cloudflare Worker over a secure WebSocket. No VPN or port forwarding. iOS manages automatic refresh timing.

## Set it up

You’ll need a build from this fork, Node.js 22 or later on the Mac, a Cloudflare account with Workers and a `workers.dev` subdomain, and Scriptable on your iPhone with interactive widget buttons. The relay uses a [SQLite Durable Object](https://developers.cloudflare.com/durable-objects/platform/pricing/), which is available on the Workers Free plan.

1. Install Insomnia from this fork and open it once. From the repo root:

   ```sh
   cd extras/ios-widget
   npm ci
   npx wrangler@4 login
   ```

2. Edit the `name` in `wrangler.toml` to a unique Worker name, then deploy. Copy the HTTPS URL Wrangler prints:

   ```sh
   npx wrangler@4 deploy
   ```

3. Set up the Mac agent, upload its two access keys as Worker secrets, and start the agent:

   ```sh
   node setup.mjs https://YOUR-WORKER.YOUR-SUBDOMAIN.workers.dev
   node setup.mjs --secrets | npx wrangler@4 secret bulk
   launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.insomnia.widget-relay.plist"
   ```

   If Insomnia isn’t in `/Applications`, pass its path as a second argument to `setup.mjs`, for example `"$HOME/Applications/Insomnia.app"`. The agent starts again at login.

4. Copy the generated `Insomnia Timer Relay.js` from `~/Library/Application Support/Insomnia Widget/relay/` into your iPhone’s **Scriptable** folder using Files. Long-press the Scriptable Home Screen widget, tap **Edit Widget**, and select **Insomnia Timer Relay**. Choose **Run Script** if presented with an interaction setting. Tap the countdown to test with a session running.

The generated script contains the phone access key. Keep it private. The repo contains templates, not a shared relay or private config. The relay accepts only predefined actions. Do not share access keys or generated configuration.

### Switching from the old setup

Select the new script in the existing widget. After verifying it, you can unload the old widget bridge if nothing else uses it. You don’t need Tailscale for this version.

### Troubleshooting

- **Wi-Fi slash:** the Mac didn’t answer. Check that it’s awake and the relay agent is running. The widget may still display the last known countdown.
- **No controls:** use a Scriptable build with interactive widget button support.
- **No time change after a tap:** tap the countdown first to see whether the request landed before retrying.


### Optional Mac integrations

This snapshot is not a turnkey installer for the optional helpers. The timer relay can run without them. Manual network switching requires the separate signed **Insomnia Network Switch.app**, macOS Accessibility approval, and, for the menu-bar detection fallback, Peekaboo with Screen Recording approval and a local build of `network-menu/MatchWifiMenu.swift`. Wi-Fi status additionally uses a location-authorized status helper. Cleanup uses a separate local `focus-mode` helper. Low Power Mode requires the Mac-side permission to change the battery setting. Missing helpers or permissions may leave their controls unavailable. No approved helper binaries, personal network settings, or credentials are included.
