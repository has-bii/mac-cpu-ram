# Run Usage Monitor locally

On a Mac with Swift 6 (Xcode or Apple Command Line Tools), run `make app` from the repository root. Double-click `.build/Usage Monitor.app` in Finder or run `open '.build/Usage Monitor.app'`. The app has no Dock icon. Click the CPU and RAM readout in the menu bar and choose **Quit** to stop it.

Run `make test` for the scripted monitor tests and `make typecheck` to check the app and tests without running them.

For a manual check, launch the app and confirm there is one `CPU — · RAM …` item and no Dock icon. CPU should show a percentage after about five seconds and respond to CPU load on subsequent roughly five-second updates (unchanged percentages need not visibly redraw). Sleep the Mac for longer than one interval, then wake it and check that CPU shows a dash until a fresh interval completes, without a burst of catch-up updates.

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
