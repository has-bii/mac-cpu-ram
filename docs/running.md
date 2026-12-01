# Run Usage Monitor locally

On a Mac with Swift 6 (Xcode or Apple Command Line Tools), run `make app` from the repository root. Double-click `.build/Usage Monitor.app` in Finder or run `open '.build/Usage Monitor.app'`. The app has no Dock icon. Left-click the CPU and RAM readout to open the Usage Popover. Right-click it and choose **Quit** to stop the app.

Run `make test` for the scripted monitor tests and `make typecheck` to check the app and tests without running them.

For Zed, install the Swift extension, run `make editor-config` (requires `python3`), and open the repository root. If Zed is already open, run `editor: restart language server` from the command palette. Rerun `make editor-config` after adding, removing, or renaming Swift files.

For a manual check, launch the app and confirm there is one `CPU — · RAM …` item and no Dock icon. CPU should show a percentage after about five seconds and respond to CPU load on subsequent roughly five-second updates (unchanged percentages need not visibly redraw). Sleep the Mac for longer than one interval, then wake it and check that CPU shows a dash until a fresh interval completes, without a burst of catch-up updates.

Check the Usage Popover: left-click the readout and confirm the popover is anchored to it with **CPU** selected. Switch to **RAM** without closing it and compare the overall percentage on each tab with its readout. With **RAM** selected, left-click the readout again to close it, then reopen and confirm **CPU** is selected. Click outside the popover to dismiss it, including once in another app. Right-click the readout with the popover both open and closed and confirm the menu contains only **Quit**.

Compare the **CPU** ([light](screenshots/cpu-light.png), [dark](screenshots/cpu-dark.png)) and **RAM** ([light](screenshots/ram-light.png), [dark](screenshots/ram-dark.png)) tabs with their references. The popover should have one surface with the same selector on both tabs. Compare the layout and colors, not the live readings; the native arrow and shadow aren’t part of the references.

On the **CPU** tab, check that the radial gauge fills clockwise from the top as usage rises. Before there’s a fresh interval, it should show a dash and **Sampling…** without a blue arc. Check that **CPU Breakdown** shows User, System, and Idle. The labels should add to 100%, with User plus System matching Overall CPU Usage. Confirm **Top Apps** starts at **Sampling…** and updates after about five seconds. Run a CPU-heavy task in an identifiable app and check that it rises in the ranking. For a rough comparison against Activity Monitor’s per-process **% CPU**, add attributable helpers and divide by the logical CPU count: here 100% means the Mac’s whole CPU capacity. Reopen the popover and check that a current breakdown appears immediately while Top Apps starts a fresh interval. After wake, the breakdown should also wait for a fresh interval.

On the **RAM** tab, check that the gauge shows used RAM as a share of installed RAM. **Top Apps** shows up to five apps by **Memory Footprint**, largest first, with long names truncated and values right-aligned. The ranking is independent of the system reading: it combines identifiable apps and their attributable helpers, and does not include every process. The **RAM Breakdown** bar divides used RAM (not installed capacity) into App, Wired, and Compressed; its note should match the used total beside the gauge. Leave the popover open for at least two five-second intervals and check that the values respond to changes in memory use.

In Activity Monitor, compare CPU with the system-wide **User + System** percentages in the CPU tab and RAM with **Memory Used ÷ Physical Memory** in the Memory tab. Look for broadly similar readings and trends, not exact parity: the sampling windows and memory accounting can differ. Choose **Quit** from the menu bar item and confirm it disappears and the process exits.

## Idle overhead baseline (#4)

Measured 2026-12-01 on a Mac16,10 (Apple M4), macOS 27.2.1 (26B131), using the optimized `make app` build from `318b0c7`. The bundle was launched with `open` and the process confirmed with `pgrep -x UsageMonitor`. The app was left idle in a normal desktop session, without interacting with it during the measurement.

| Process metric                            | Observed                                                                                |
| ----------------------------------------- | --------------------------------------------------------------------------------------- |
| CPU (`%CPU`, not the system-wide readout) | 0.0–0.3% per interval                                                                   |
| Memory footprint (`MEM`)                  | 13,489 KiB at the start; 13 MiB in a separate snapshot after the run (rounded by `top`) |
| Idle wakeups (`IDLEW`, process only)      | 33 over 61 seconds (~0.54/s)                                                            |

Method: run `top -l 13 -s 5 -c d -pid <PID> -stats pid,command,cpu,mem,idlew` with the running app’s PID. Use the first row for the initial absolute `MEM`, then use the 12 subsequent rows for the CPU range and sum of `IDLEW`; subsequent `MEM` rows are deltas, not footprints. For a separate absolute memory snapshot, use `top -l 1 -pid <PID> -stats pid,command,mem`. These are reference measurements, not pass/fail thresholds.

**Still to verify at the Mac:** Finder launch, menu bar item count, Dock absence, menu Quit, awake cadence, sleep/wake behavior, and both Activity Monitor comparisons. The measurement session lacked Accessibility access and could not capture the display; the build's `LSUIElement` setting was confirmed, but that is not a visual Dock check.
