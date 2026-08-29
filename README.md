# LinkLoad

LinkLoad is a lightweight, native macOS menu bar monitor for wired Ethernet,
CPU load, and best-effort GPU load.

The menu bar keeps Ethernet visible and shows the higher of CPU and GPU
utilization with a compact source marker such as `C 72%` or `G 84%`. CPU wins
equal ties. The detail panel keeps both readings separate and reports physical
Ethernet link state, IP addressing, and wired route reachability.

CPU load is a 0-100% aggregate across the whole CPU, not a per-core maximum.
GPU load is the busiest valid 0-100% reading when macOS reports more than one
accelerator.

LinkLoad performs no HTTP probe and sends no telemetry. Wired reachability is
the route status reported by macOS, not a promise that every website is
reachable.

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

Launch at Login is opt-in from the LinkLoad panel. It uses macOS's native login
item service and shows when approval is required, with a shortcut to the
relevant System Settings page. LinkLoad reads the login-item status when it
starts and whenever the panel opens; it changes registration only when you use
the toggle.

Launch at Login works from the packaged `LinkLoad.app`, not a `swift run`
development executable. Move the app to `/Applications` before enabling it so
the saved login-item path remains stable.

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
