# Run Usage Monitor locally

On a Mac with Swift 6 (Xcode or Apple Command Line Tools), run `make app` from the repository root. Double-click `.build/Usage Monitor.app` in Finder or run `open '.build/Usage Monitor.app'`. The app has no Dock icon. Click the CPU and RAM readout in the menu bar and choose **Quit** to stop it.

Run `make test` for the scripted monitor tests and `make typecheck` to check the app and tests without running them.

For a manual check, launch the app and confirm there is one `CPU — · RAM …` item and no Dock icon. CPU should show a percentage after the first sampling interval and respond to CPU load. After sleep, CPU should show a dash again until a fresh interval completes. Compare RAM against Activity Monitor’s Memory Used divided by Physical Memory (exact parity is not expected). Confirm the item disappears after Quit.
