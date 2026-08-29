# LinkLoad

LinkLoad is a lightweight, native macOS menu bar monitor for wired Ethernet,
CPU load, and best-effort GPU load.

The menu bar keeps Ethernet visible and shows the higher of CPU and GPU
utilization with a compact source marker such as `C 72%` or `G 84%`. CPU wins
equal ties. The detail panel keeps both readings separate and reports physical
Ethernet link state, IP addressing, and wired route reachability.

LinkLoad performs no HTTP probe and sends no telemetry. Wired reachability is
the route status reported by macOS, not a promise that every website is
reachable.

## Requirements

- macOS 13 or later
- Swift 6.0 or later
- Apple Command Line Tools or Xcode

LinkLoad has no third-party dependencies. It can be built and shared unsigned.
Unsigned downloads may require users to approve the app in macOS privacy and
security settings.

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

The GPU percentage comes from best-effort IOKit accelerator statistics. Apple
does not document those property names as a stable system-wide utilization API,
so LinkLoad reports GPU as unavailable on machines that do not expose them. It
never substitutes a false 0% reading.

## Unsigned builds

The build script intentionally creates an unsigned app. This is suitable for
source sharing and local builds, but downloaded copies can trigger Gatekeeper.
Users can build LinkLoad from source or explicitly approve the downloaded app in
System Settings. Developer ID signing and notarization can be added later
without changing the app architecture.

## License

MIT
