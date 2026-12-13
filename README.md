# LinkLoad

LinkLoad is a small, native macOS menu bar app for network status (Ethernet
and Wi-Fi) with live speed, aggregate CPU load, best-effort GPU load, physical
RAM use and memory pressure, and the apps using the most CPU or memory.

<p align="center">
  <img src="docs/images/linkload-system-load.png" alt="LinkLoad panel showing CPU, GPU, and RAM with five-minute history, the top apps, and network status with live speed" width="420">
  <img src="docs/images/linkload-controls.png" alt="LinkLoad panel showing Window Snapping and Launch at Login controls" width="420">
</p>

The menu bar icon shows the active connection, Ethernet or Wi-Fi, and the
label displays whichever is higher between aggregate CPU load and best-effort
GPU load. It uses a compact label such as `C 72%` or `G 84%`. CPU wins an equal
tie. Click the menu bar item to see CPU, GPU, RAM, top apps, and network
details.

## Download and install

The downloaded app requires macOS 13 or later and supports both Apple silicon
and Intel Macs. It does not require Xcode or a separate Swift installation.

1. Open the [latest GitHub Release](https://github.com/calvintancy/LinkLoad/releases/latest)
   and download `LinkLoad-ad-hoc-signed.zip`. You can also use the
   [direct download link](https://github.com/calvintancy/LinkLoad/releases/latest/download/LinkLoad-ad-hoc-signed.zip).
2. Unzip the download. Some browsers do this automatically.
3. Move `LinkLoad.app` to `/Applications`. Do this before you turn on Launch at
   Login because that setting saves the app's absolute path.
4. In Finder, open Applications and double-click LinkLoad.

The release has an ad-hoc signature and is not notarized. Gatekeeper may block
the first launch because macOS cannot verify an identified developer. To
approve this specific download:

1. Close the first warning without moving LinkLoad to the Bin.
2. Open **System Settings > Privacy & Security**.
3. Scroll to **Security**. Find the message that LinkLoad was blocked, then
   click **Open Anyway**. This control appears only after a blocked launch
   attempt and may disappear after about an hour.
4. Authenticate with your Mac login if prompted.
5. In the final confirmation, click **Open**.

Only approve the copy you downloaded from this repository. The release also
includes a [SHA-256 checksum file](https://github.com/calvintancy/LinkLoad/releases/latest/download/LinkLoad-ad-hoc-signed.zip.sha256)
for checking the ZIP.

LinkLoad has no Dock icon. Look for its item in the menu bar, and use **Quit
LinkLoad** in the panel when you want to stop it. Updates are manual. Download a
new release ZIP and replace the existing app in `/Applications`.

## What LinkLoad reports

- CPU is aggregate load across the whole CPU, from 0 to 100%. It is not the
  busiest individual core.
- GPU is the busiest valid reading when macOS reports more than one
  accelerator. LinkLoad reads best-effort IOKit accelerator statistics. Apple
  does not document those property names as a stable system-wide utilization
  API, so GPU load may be unavailable on some Macs. LinkLoad does not replace a
  missing reading with a false 0%.
- RAM follows the physical-memory occupancy used by Apple's `top` command. It
  counts wired, active, inactive, and compressor pages against installed
  physical memory. The bar's colour shows macOS memory pressure: green for
  normal, yellow for high, red for critical. RAM never changes the CPU or GPU
  label in the menu bar.
- Top apps lists the three apps using the most CPU or memory. CPU is each
  app's share of the whole Mac, so 100% means every core is busy. Helper
  processes count toward their app, so a browser's tabs add up under the
  browser. Safari's web pages run in shared WebKit processes, so they appear
  as `com.apple.WebKit.WebContent` rather than under Safari. Memory is
  resident memory, which can differ from Activity Monitor's Memory column.
  Only your own processes are listed, so system services such as
  WindowServer do not appear. LinkLoad leaves itself out, and it samples
  only while the panel is open.
- Network shows the connection macOS is using now (Ethernet or Wi-Fi), each
  adapter's link state and local IP addresses, and the route state reported by
  macOS. **Reachable** means macOS has a route over the active connection. It
  does not prove that the internet or a particular website is reachable.

LinkLoad sends no telemetry and makes no HTTP reachability probe.

## Window snapping

Window Snapping is off by default. Turn it on in the LinkLoad panel, choose
**Grant Access**, and allow LinkLoad under **System Settings > Privacy &
Security > Accessibility**. LinkLoad does not request this permission at
launch or reserve shortcuts before access is granted.

The shortcut is fixed to `Control + Option + Command + Arrow`.

| Shortcut | Result |
| --- | --- |
| `Control + Option + Command + Left` | Move the focused window to the left half of its current display. |
| `Control + Option + Command + Right` | Move the focused window to the right half of its current display. |
| `Control + Option + Command + Left` or `Control + Option + Command + Right`, then `Control + Option + Command + Up` | Move it to the matching top-left or top-right quarter. |
| `Control + Option + Command + Down` after a left or right half, or after a top quarter | Move it to the matching bottom-left or bottom-right quarter. |
| `Control + Option + Command + Up` with no active chain | Maximize the window to the display's usable area. |
| `Control + Option + Command + Down` after a bottom quarter or maximize | Restore the frame saved at the start of the chain. |

Down does nothing when there is no active chain to restore. A manual move or
resize, a focus change, or a display-layout change ends the restore chain.
LinkLoad uses each display's visible area, so snapped windows avoid the menu bar
and Dock. If an app keeps its own window size, such as the fixed width of System
Settings, LinkLoad keeps that size. The window sits against the display edges
the snap area touches and is centered between opposite edges it can't fill.

LinkLoad registers all four arrow shortcuts exclusively as one set. If another
app owns any one of them, LinkLoad releases the other three and shows
**Shortcut unavailable**. Free the conflicting shortcut, then choose **Retry**.
Turning Window Snapping off releases the complete set immediately. The enabled
choice remains saved when Accessibility permission is missing or another app
owns a shortcut.

Accessibility approval is tied to the built app's identity. After an ad-hoc
rebuild, macOS may require you to remove and re-add `/Applications/LinkLoad.app`
under Accessibility.

## Launch at login

Launch at Login is off by default and works only from the packaged
`LinkLoad.app`, not a `swift run` development process. Move the app to
`/Applications` before enabling it.

The toggle writes or removes the per-user LaunchAgent at
`~/Library/LaunchAgents/app.linkload.LinkLoad.plist`. That file stores the
packaged executable's absolute path. LinkLoad reads it at startup and whenever
you open the panel, but writes or removes it only when you use the control. If
the app moved or the file is malformed, the panel marks it as needing repair so
you can rewrite or remove it from the same control.

The LaunchAgent does not require a Developer ID certificate. Ad-hoc signing
provides bundle integrity for that build but is separate from Launch at Login.

## Build from source

Source builds require macOS 13 or later, Swift 6.0 or later, and Apple Command
Line Tools or Xcode. LinkLoad has no third-party dependencies.

```sh
./Scripts/check-core.sh
./Scripts/build-app.sh
open dist/LinkLoad.app
```

Apple Command Line Tools can compile LinkLoad, run the local core checks, and
build the app bundle. The standalone tools do not include Apple's `xctest`
launcher, so `swift test` runs in GitHub Actions and in local environments with
full Xcode.

The normal build targets the current Mac. A universal Apple silicon and Intel
build requires full Xcode:

```sh
UNIVERSAL=1 ./Scripts/build-app.sh
```

GitHub Actions uses universal mode to create
`LinkLoad-ad-hoc-signed.zip`. Public release binaries come from that workflow,
not from a local single-architecture ZIP.

For a three-second telemetry check without opening the panel:

```sh
LINKLOAD_DIAGNOSTICS=1 swift run LinkLoad
```

Diagnostic output includes local IP addresses. Redact those addresses before
posting the output in an issue, discussion, chat, or other public place.

To measure one running build for 15 seconds, pass its process ID to the energy
probe:

```sh
swift Scripts/measure-energy.swift <pid> 15
```

## Ad-hoc signing

The build script signs the app with `codesign --force --sign -` and verifies the
result. This is not a Developer ID signature, and the app is not notarized. The
signature does not bypass Gatekeeper for downloads. No Developer ID certificate
is needed for source builds. Developer ID signing and notarization can be added
later without changing the app architecture.

LinkLoad does not include an automatic updater.

## License

MIT
