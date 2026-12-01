# Usage Monitor

Usage Monitor is a native macOS menu bar app that shows system-wide CPU and RAM usage side by side. Click the readout for a breakdown and to see which apps are using the most resources. It runs without a Dock icon.

## Build and run

You’ll need macOS, `make`, and Apple Swift 6 with a macOS SDK, available through Xcode or the Xcode Command Line Tools.

From the repository root:

```sh
make app
open '.build/Usage Monitor.app'
```

Left-click the menu bar readout to open the popover, then select the **CPU** or **RAM** tab. Right-click it and choose **Quit** to exit. Readings update roughly every five seconds.

## What the readings mean

- **CPU:** See overall usage, usage per logical CPU, and the apps using the most CPU. System-wide 100% means all logical CPUs are fully busy. An individual app can exceed 100% because its usage is measured against one logical CPU.
- **RAM:** See overall usage, a breakdown into app, wired, and compressed memory, and the apps using the most memory. The RAM percentage excludes reclaimable file caches and swap. It measures how much RAM is in use, not Memory Pressure.

See the [glossary](GLOSSARY.md) for the full definitions.

## Development

```sh
make test       # Compile and run the tests
make typecheck  # Type-check the app and tests without running them
```

See [Running locally](docs/running.md) for more details.
