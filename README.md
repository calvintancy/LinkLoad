# LinkLoad

LinkLoad is a lightweight macOS menu bar monitor for wired Ethernet, CPU load,
and best-effort GPU load.

The menu bar shows the higher of CPU and GPU utilization with a compact source
marker. The detail panel keeps both readings separate and reports physical
Ethernet link state, IP addressing, and wired route reachability.

## Requirements

- macOS 13 or later
- Swift 6.0 or later
- Apple Command Line Tools or Xcode

LinkLoad has no third-party dependencies. It can be built and shared unsigned.
Unsigned downloads may require users to approve the app in macOS privacy and
security settings.

## Development

```sh
swift test
./Scripts/build-app.sh
open dist/LinkLoad.app
```

## License

MIT
