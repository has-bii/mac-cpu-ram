# Usage Monitor

Usage Monitor is a native macOS menu bar app that shows system-wide CPU and RAM usage side by side. Click the readout for a breakdown and to see which apps are using the most resources. It runs without a Dock icon.

![Usage Monitor menu bar readout showing CPU at 8% and RAM at 65%](docs/screenshots/menu-bar.png)

## Design previews

The CPU and RAM tab designs in light and dark mode, exported from [FigCraft](design.figcraft).

### CPU tab

<p>
  <img src="docs/screenshots/cpu-light.png" width="300" alt="CPU tab design in light mode showing a radial usage gauge, top apps, and a CPU breakdown">
  <img src="docs/screenshots/cpu-dark.png" width="300" alt="CPU tab design in dark mode showing a radial usage gauge, top apps, and a CPU breakdown">
</p>

### RAM tab

<p>
  <img src="docs/screenshots/ram-light.png" width="300" alt="RAM tab design in light mode showing a capacity gauge, top apps by memory footprint, and a RAM breakdown">
  <img src="docs/screenshots/ram-dark.png" width="300" alt="RAM tab design in dark mode showing a capacity gauge, top apps by memory footprint, and a RAM breakdown">
</p>

## Build and run

You’ll need macOS, `make`, and Apple Swift 6 with a macOS SDK, available through Xcode or the Xcode Command Line Tools.

From the repository root:

```sh
make app
open '.build/Usage Monitor.app'
```

Left-click the menu bar readout to open the popover, then select the **CPU** or **RAM** tab. Right-click it and choose **Quit** to exit. The readout updates roughly every two seconds. The breakdowns and both Top Apps rankings update at the same cadence while the popover is open. RAM Top Apps can appear on the first successful scan; CPU Top Apps waits for a valid sampling interval.

**Launch at Login** requires macOS 13 or later. To enable or disable it, right-click the menu bar readout and choose **Launch at Login**. When checked, Usage Monitor starts in the menu bar when you sign in, without opening the popover. It’s off by default.

## What the readings mean

- **CPU:** See overall usage across all logical CPUs, the user/system/idle breakdown, and the apps using the most CPU. Overall usage and app shares both use the whole Mac’s CPU capacity: 100% means all logical CPUs are fully busy.
- **RAM:** See how much of the installed RAM is in use, a breakdown of used RAM into app, wired, and compressed memory, and the apps with the largest memory footprints. The RAM percentage excludes reclaimable file caches and swap. It measures how much RAM is in use, not Memory Pressure.

See the [glossary](GLOSSARY.md) for the full definitions.

## Development

```sh
make test       # Compile and run the tests
make typecheck  # Type-check the app and tests without running them
```

See [Running locally](docs/running.md) for more details.
