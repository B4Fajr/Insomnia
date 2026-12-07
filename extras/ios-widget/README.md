# iPhone widget

See what’s left on your Insomnia timer and adjust it from your iPhone. The eye opens when a session is active and closes at zero.

<img src="widget-preview.jpg" alt="iPhone widget with the open Insomnia eye, 5 hours and 48 minutes remaining, and refresh, plus, and minus buttons" width="260">

- **↻** Refresh.
- **+** Add one hour to an active session.
- **−** Take off one hour. At zero, Insomnia ends the session through its normal recovery process.

The widget requests updates from iOS, but iOS decides when to run them. Tap **↻** if the display is stale. A Wi-Fi slash means the Mac couldn’t be reached, not that the timer ended.

## Set it up

1. Build and install **this fork** from source with `./scripts/install.sh`. Open Insomnia. The add-on needs the fork's `--session shorten` command, which isn't in the upstream build.
2. Install [Tailscale](https://tailscale.com/download) on both devices and add them to the same private network. Keep your Mac awake and reachable. Copy both devices’ Tailscale IPv4 addresses.
3. From the repo on your Mac, run:

   ```sh
   python3 extras/ios-widget/setup.py MAC_TAILSCALE_IP IPHONE_TAILSCALE_IP
   ```

4. Install [Scriptable](https://apps.apple.com/app/scriptable/id1405459188) on your iPhone. Create a script and paste [Insomnia Timer.js](Insomnia%20Timer.js). Replace the endpoint and key at the top with the values printed by setup. Run it once, then assign it to a small Scriptable widget on your Home Screen.
5. Turn off Wi-Fi on your iPhone, leave Tailscale connected, and tap **↻** to test over cellular.

## What the Mac runs

Setup installs a per-user background service. The service listens only on the Mac’s Tailscale address and requires a private key. Status is available to the configured iPhone or the Mac itself; only the configured iPhone can send timer actions. It accepts two fixed commands, not arbitrary shell input. Don’t expose the service with port forwarding or Tailscale Funnel. Don’t commit your key.

To remove the bridge, unload it and remove its LaunchAgent. This does not remove Insomnia:

```sh
launchctl bootout "gui/$(id -u)/app.insomnia.ios-widget"
rm "$HOME/Library/LaunchAgents/app.insomnia.ios-widget.plist"
```
