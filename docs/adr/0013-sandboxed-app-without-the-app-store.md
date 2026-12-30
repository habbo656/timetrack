# The app runs in App Sandbox, without the App Store

The app is sandboxed (#141), although it does not go into the App Store (docs/adr/0002). A flaw in the app or in a package can then reach only what the app needs, not all of the user's files. The app needs no permission beyond the sandbox itself, except for one folder, the calendars and Ollama:

- `com.apple.security.app-sandbox`
- `com.apple.security.temporary-exception.files.home-relative-path.read-write` for `~/Library/Application Support/Timetrack Widgets/`, where it writes the widgets' file (docs/adr/0010). An App Group would need a Team ID, which an ad-hoc signed app does not have.
- `com.apple.security.personal-information.calendars`, since #3: lets macOS ask the user for access when they connect their calendars (docs/adr/0016)
- `com.apple.security.network.client`, since #161: lets the app ask Ollama for Project Summaries. The sandbox cannot limit it to one address; the app contacts only the one the user entered, and only when Ollama is selected (docs/adr/0017)

The store lies in the app's container, `~/Library/Containers/de.habbo656.timetrack/Data/Library/Application Support/Timetrack`, next to its preferences. An exception for its old folder would have kept it in place, but the container also protects it: macOS asks the user before another app reads it.

Tested on macOS 27.3 (#140, #141): shortcuts, inactivity, screen lock, login item and Foundation Models work in the sandbox. An app with another ad-hoc signature, as after each update, opens the same container without a prompt.

## Consequences

- **Data of v0.3.0 and earlier is not taken over.** The first sandboxed version starts empty, with the introduction. There were no users yet, so a migration was not worth its risk. Only the preferences (shortcuts, window positions) come along: macOS itself moves them when it creates the container, also when that happens in a snapshot run. The old folder `~/Library/Application Support/Timetrack` stays untouched; its content can be copied into the container by hand, as when restoring a backup.
- The app can create files only in its container. `--snapshot` therefore also writes to the standard output (`docs/agents/snapshots.md`).
- A feature that needs more, such as the microphone, needs its own entitlement in `project.yml` and a mention here.
