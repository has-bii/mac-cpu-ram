# Run Usage Monitor locally

On a Mac with Swift 6 (Xcode or Apple Command Line Tools), run `make app` from the repository root. Double-click `.build/Usage Monitor.app` in Finder or run `open '.build/Usage Monitor.app'`. The app has no Dock icon. Left-click the CPU and RAM readout to open the Usage Popover. Right-click it and choose **Quit** to stop the app.

Run `make test` for the scripted monitor tests and `make typecheck` to check the app and tests without running them.

For Zed, install the Swift extension, run `make editor-config` (requires `python3`), and open the repository root. If Zed is already open, run `editor: restart language server` from the command palette. Rerun `make editor-config` after adding, removing, or renaming Swift files.

For a manual check, launch the app and confirm there is one `CPU — · RAM …` item and no Dock icon. RAM should be available on the first successful sample, and CPU should show a percentage after a fresh interval (normally about one second). With the popover closed, vary CPU load and memory use and check that both percentages update roughly every second. An unchanged rounded value need not visibly redraw.

Check the Usage Popover: left-click the readout and confirm the popover is anchored to it with **CPU** selected. Switch between **CPU** and **RAM** without closing it. Compare each tab’s overall percentage with its readout and check that switching shows the latest Top Apps ranking without resetting it to **Sampling…** once it has data. With **RAM** selected, left-click the readout again to close it, then reopen and confirm **CPU** is selected. Click outside the popover to dismiss it, including once in another app. Right-click the readout with the popover both open and closed and confirm it closes the popover and opens the menu. On macOS 13 or later, **Launch at Login** appears above **Quit**; on older versions where the app runs, only **Quit** appears.

On macOS 13 or later, start with no existing login item and confirm **Launch at Login** is unchecked. Enable it (approve it in System Settings if prompted), reopen the menu, and confirm it’s checked. Sign out and back in and confirm the readout appears without opening the popover. Turn the item off in System Settings and confirm the checkmark clears the next time you open the menu. While approval is pending, reopen the menu, choose **Launch at Login**, and confirm **Turn Off Launch at Login** can withdraw the registration. Re-enable it, then disable it from the menu, quit the app, and sign out and back in to confirm it no longer starts automatically.

Compare the **CPU** ([light](screenshots/cpu-light.png), [dark](screenshots/cpu-dark.png)) and **RAM** ([light](screenshots/ram-light.png), [dark](screenshots/ram-dark.png)) tabs with their references. The popover should have one surface with the same selector on both tabs. Compare the layout and colors, not the live readings; the native arrow and shadow aren’t part of the references.

On the **CPU** tab, check that the radial gauge fills clockwise from the top as usage rises. Before there’s a fresh interval, it should show a dash and **Sampling…** without a blue arc. Check that **CPU Breakdown** shows User, System, and Idle. The labels should add to 100%, with User plus System matching Overall CPU Usage. Confirm **Top Apps** starts at **Sampling…** and stays there until the first valid interval (normally about one second). Vary CPU load in an identifiable app and check that the breakdown and ranking update roughly every second. For a rough comparison against Activity Monitor’s per-process **% CPU**, add attributable helpers and divide by the logical CPU count: here 100% means the Mac’s whole CPU capacity. Reopen the popover and check that the current system breakdown appears immediately while CPU Top Apps starts a fresh interval.

On the **RAM** tab, check that the gauge shows used RAM as a share of installed RAM. **Top Apps** shows up to five apps by **Memory Footprint**, largest first, with long names truncated and values right-aligned. The ranking is independent of the system reading: it combines identifiable apps and their attributable helpers, and does not include every process. The **RAM Breakdown** bar divides used RAM (not installed capacity) into App, Wired, and Compressed; its note should match the used total beside the gauge. Open the popover and switch promptly to RAM: Top Apps should be available from the first successful scan, without waiting for a CPU interval. Change memory use in an identifiable app and check that the breakdown and ranking update roughly every second.

Sleep the Mac for several intervals and wake it. If the popover remains open, check that CPU Breakdown and CPU Top Apps wait for fresh intervals, RAM Breakdown and RAM Top Apps return on their first successful sample and scan, and both tabs resume without a burst of catch-up updates. Repeat with the popover closed: the readout should show RAM promptly and a CPU dash until a fresh interval completes.

In Activity Monitor, compare CPU with the system-wide **User + System** percentages in the CPU tab and RAM with **Memory Used ÷ Physical Memory** in the Memory tab. Look for broadly similar readings and trends, not exact parity: the sampling windows and memory accounting can differ. Choose **Quit** from the menu bar item and confirm it disappears and the process exits.

## One-second cadence: process CPU comparison (#13)

Measured 2026-12-01 on an Apple M4 Mac mini (`Mac16,10`), macOS 27.2.1 (`26B131`). Both builds used `make app` (`swiftc -O`): five-second `f7cdeef` and one-second `d1f5a1e`. The same desktop apps were left running, with no synthetic load, no interaction during the windows, and only one Usage Monitor process at a time. Both open-popover runs used the CPU tab; both rankings continue to update on that tab.

| Usage Popover | Five-second mean (range) | One-second mean (range) |             Mean change |
| ------------- | -----------------------: | ----------------------: | ----------------------: |
| Closed        |         0.48% (0.0–2.1%) |        0.45% (0.1–0.9%) | −0.03 percentage points |
| Open, CPU tab |         1.07% (0.9–1.2%) |        4.53% (4.2–4.9%) | +3.46 percentage points |

For each case, let the app settle, then run `top -l 13 -s 5 -c d -pid <PID> -stats pid,command,cpu`. Discard the first row for the process; the next 12 rows cover about 60 seconds. The table reports the arithmetic mean and range of `top`’s per-process `%CPU` samples, not the system CPU Usage shown by the app. These are single windows; desktop activity and interval rounding add noise. In particular, the closed result does not establish a CPU saving. These measurements do not measure battery life.

A separate awake check used changing CPU and memory load in an identifiable app. RAM was present on launch while CPU waited for a fresh interval. After opening, RAM Top Apps was visible within about 0.4 seconds and CPU Top Apps was initially **Sampling…** and produced a result after about 1.2–1.3 seconds. The readout, both breakdowns, and both rankings updated about once a second when values changed. Switching tabs showed the latest rankings; reopening restarted CPU Top Apps sampling without clearing the current CPU Breakdown. The scripted wake/reset checks passed; a physical sleep/wake check is still pending.

## Historical idle overhead baseline (#4)

This closed-popover baseline predates the one-second cadence. It is not a matched before/after comparison for #13.

Measured 2026-12-01 on a Mac16,10 (Apple M4), macOS 27.2.1 (26B131), using the optimized `make app` build from `318b0c7`. The bundle was launched with `open` and the process confirmed with `pgrep -x UsageMonitor`. The app was left idle in a normal desktop session, without interacting with it during the measurement.

| Process metric                            | Observed                                                                                |
| ----------------------------------------- | --------------------------------------------------------------------------------------- |
| CPU (`%CPU`, not the system-wide readout) | 0.0–0.3% per interval                                                                   |
| Memory footprint (`MEM`)                  | 13,489 KiB at the start; 13 MiB in a separate snapshot after the run (rounded by `top`) |
| Idle wakeups (`IDLEW`, process only)      | 33 over 61 seconds (~0.54/s)                                                            |

Method: run `top -l 13 -s 5 -c d -pid <PID> -stats pid,command,cpu,mem,idlew` with the running app’s PID. Use the first row for the initial absolute `MEM`, then use the 12 subsequent rows for the CPU range and sum of `IDLEW`; subsequent `MEM` rows are deltas, not footprints. For a separate absolute memory snapshot, use `top -l 1 -pid <PID> -stats pid,command,mem`. These are reference measurements, not pass/fail thresholds.

The historical session did not verify Finder launch, menu bar item count, Dock absence, menu Quit, awake cadence, sleep/wake behavior, or either Activity Monitor comparison. The measurement session lacked Accessibility access and could not capture the display; the build's `LSUIElement` setting was confirmed, but that is not a visual Dock check.
