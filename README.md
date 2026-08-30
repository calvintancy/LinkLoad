# LinkLoad

LinkLoad is a lightweight, native macOS menu bar monitor for wired Ethernet,
CPU load, best-effort GPU load, and physical RAM occupancy.

The menu bar keeps Ethernet visible and shows the higher of CPU and GPU
utilization with a compact source marker such as `C 72%` or `G 84%`. CPU wins
equal ties. The detail panel keeps CPU, GPU, and RAM separate and reports
physical Ethernet link state, IP addressing, and wired route reachability.

CPU load is a 0-100% aggregate across the whole CPU, not a per-core maximum.
GPU load is the busiest valid 0-100% reading when macOS reports more than one
accelerator.

RAM follows Apple `top`'s physical-memory occupancy definition: wired, active,
inactive, and compressor pages divided by installed physical memory. It is not
memory pressure or swap usage, and it never changes the CPU/GPU menu title.

LinkLoad performs no HTTP probe and sends no telemetry. Wired reachability is
the route status reported by macOS, not a promise that every website is
reachable.

## Window snapping

Window Snapping is opt-in and defaults Off. Enable it from the LinkLoad panel,
then grant LinkLoad access in **System Settings > Privacy & Security >
Accessibility** when asked. LinkLoad does not request permission at launch and
does not reserve shortcuts until access has been granted. The enabled choice is
preserved if permission is missing or another app owns the shortcut.

The shortcut is fixed to `Control + Command + Arrow`. It avoids the Option key
because Terminal profiles can map Option to Meta. Left and Right move the
focused ordinary window to that half of its current display.
Press Up after Left or Right for the matching top quarter, or Down for the
bottom quarter; another Down from the bottom quarter restores the original
frame. Up by itself maximizes to the display's usable area, and Down then
restores. A manual move or resize, focus change, or display-layout change ends
the restore chain. LinkLoad uses each display's visible area, so the menu bar
and Dock stay clear.

All four arrow shortcuts are acquired exclusively as one set. If another app
has registered any one as a global hotkey, LinkLoad releases the others and
shows **Shortcut unavailable** with a Retry action. Turning Window Snapping Off
immediately releases the complete set. Accessibility approval is tied to the
built app's identity; after an ad-hoc rebuild, macOS may require removing and
re-adding `/Applications/LinkLoad.app` in Accessibility settings.

## Requirements

- macOS 13 or later
- Swift 6.0 or later
- Apple Command Line Tools or Xcode

LinkLoad has no third-party dependencies. The build script applies an ad-hoc
signature, so no Developer ID certificate is required. The app is not Developer
ID signed or notarized, and downloaded copies can still require approval in
macOS Privacy & Security because normal Gatekeeper behavior remains.

## Development

```sh
./Scripts/check-core.sh
./Scripts/build-app.sh
open dist/LinkLoad.app
```

For a three-second live telemetry check without opening the popover:

```sh
LINKLOAD_DIAGNOSTICS=1 swift run LinkLoad
```

To measure one running build for 15 seconds, pass its process ID to the energy
probe:

```sh
swift Scripts/measure-energy.swift <pid> 15
```

Full Xcode is optional. Apple Command Line Tools can compile LinkLoad, run the
local core checks, and build the app bundle. The standalone tools do not include
Apple's `xctest` launcher, so `swift test` is executed in GitHub Actions and in
local environments that have Xcode installed.

The normal build targets the current Mac. A universal Apple Silicon and Intel
build requires full Xcode:

```sh
UNIVERSAL=1 ./Scripts/build-app.sh
```

GitHub Actions uses this universal mode for the downloadable artifact.
The resulting archive is named `LinkLoad-ad-hoc-signed.zip`.

## Launch at login

Launch at Login is opt-in from the LinkLoad panel. The toggle writes or removes
the per-user LaunchAgent at
`~/Library/LaunchAgents/app.linkload.LinkLoad.plist`. The plist asks macOS to run
the packaged app at login using its absolute executable path. LinkLoad reads
the plist when it starts and whenever the panel opens; it writes or removes the
file only when you use the control. A moved-app or malformed plist is shown as
needing repair, and can be rewritten or removed from the same control.

Launch at Login works from the packaged `LinkLoad.app`, not a `swift run`
development executable. Move the app to `/Applications` before enabling it so
the absolute path saved in the LaunchAgent remains stable. This per-user
LaunchAgent does not require a Developer ID certificate. Ad-hoc signing provides
bundle integrity for this build, but it is separate from Launch at Login.

The GPU percentage comes from best-effort IOKit accelerator statistics. Apple
does not document those property names as a stable system-wide utilization API,
so LinkLoad reports GPU as unavailable on machines that do not expose them. It
never substitutes a false 0% reading.

## Ad-hoc signing

The build script signs the app with `codesign --force --sign -` and verifies the
result. This is an ad-hoc signature: it is not a Developer ID signature and the
app is not notarized. It is suitable for source sharing and local builds, but it
does not bypass Gatekeeper for downloaded copies. Users can build LinkLoad from
source or explicitly approve the downloaded app in System Settings. Developer
ID signing and notarization can be added later without changing the app
architecture.

## License

MIT
