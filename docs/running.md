# Run Usage Monitor locally

On a Mac with Swift 6 (Xcode or Apple Command Line Tools), run `make app` from the repository root. Double-click `.build/Usage Monitor.app` in Finder or run `open '.build/Usage Monitor.app'`. The app has no Dock icon. Click the RAM readout in the menu bar and choose **Quit** to stop it.

Run `make test` for the scripted monitor tests and `make typecheck` to check the app and tests without running them.

For a manual check, launch the app, confirm there is one RAM item and no Dock icon, and compare the percentage against Activity Monitor’s Memory Used divided by Physical Memory (exact parity is not expected). Check that the reading changes under varying memory load, resumes after sleep, and disappears after Quit.
