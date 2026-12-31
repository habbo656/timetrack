# Snapshots and launch options

The agent has no screen-recording permission; instead the app renders a window into a PNG from inside and quits:

```sh
timeout 20 build/Build/Products/Debug/Timetrack.app/Contents/MacOS/Timetrack --now 2026-12-17T15:20:00 --snapshot report - > <png>
```

`-` writes the PNG to the standard output. The app is sandboxed (`docs/adr/0013-sandboxed-app-without-the-app-store.md`) and can create a file by itself only in its container, `~/Library/Containers/de.habbo656.timetrack/Data`; a path elsewhere fails with "no permission".

The menu cannot be snapshotted. The only way to check it is `--describe-menubar`, which prints icon, title, tooltip and the menu as text and quits.

The options are part of every build, also of the released app (`docs/adr/0012-debug-options-in-release-builds.md`). They are read in `App/Shared/LaunchOptions.swift`. Add new window names to `AppDelegate.takeSnapshot` as UI tickets add windows, and new options to the tables below.

## Testing with the installed app

In Terminal, with `app=/Applications/Timetrack.app/Contents/MacOS/Timetrack` (or the path of a Debug build). **Always pass `--now`:** it alone guarantees demo data, so that a mistyped option cannot reach the real store.

```sh
# Use the app by hand on demo data, at a fixed time. Quit it from its menu, or with Ctrl-C.
"$app" --now 2026-12-17T15:20:00

# The same as a new user, from the introduction on
"$app" --now 2026-12-17T15:20:00 --introduction welcome

# Click through the Report while the language model is being prepared; open the Report from the menu
"$app" --now 2026-12-17T15:20:00 --summarize preparing

# A picture of one window, in German
"$app" --now 2026-12-17T15:20:00 --snapshot report - --report-period month -AppleLanguages "(de)" -AppleLocale de_DE > ~/Desktop/report.png

# The menu bar as text, after starting an Activity
"$app" --now 2026-12-17T15:20:00 --submit "Fix login @Acme" --describe-menubar
```

The clock stands still at `--now`: running times do not grow, and a Time Entry started and stopped in such a run is discarded for having no length. Quit your own Timetrack first when testing by hand: otherwise there are two icons in the menu bar, and both register the global shortcuts.

## Isolated runs

Runs with `--snapshot`, `--describe-menubar`, `--introduction` or `--now` are isolated: they use an in-memory store with demo data. A plain run reads and writes the real store in the app's container (`docs/adr/0006-project-store-location-and-demo-seeding.md`). So does a run whose only option of these is incomplete or mistyped: `--snapshot` without a path, `--introduction` with an unknown step, `--now` without a value. A `--now` value the app cannot read still isolates and counts as the present time, cut to the minute.

Isolated runs also

- do not watch for Teams calls (`CallMonitor`)
- use simulated calendars, never the user's; "Connect…" succeeds at once
- use a simulated Ollama and send nothing over the network, except with `--ollama real`
- do not watch idle time, lock or sleep (`AwayMonitor`), since the pinned clock does not match the system idle time
- show no no-timer reminder notifications (the app asks for notification permission in the introduction or when the first reminder is due, not at launch)
- record no heartbeat and skip crash recovery at launch
- do not update the widgets
- never change the system login items

**The other options in a plain run** cannot change the real store. `--report-period`, `--report-date`, `--activities`, `--project`, `--settings-tab` and `--menu-bar-display` change what is shown, not what is stored; the rest have no effect.

**Global shortcuts are not isolated.** They are stored in the preferences, not in the store: recording one in an isolated run changes it for the real app, too.

**Window frames are not isolated.** The Report, Projects, Settings and introduction windows restore and save their position and size under their autosave names (`HostedWindowController`, `ReportWindowController`) in the preferences of the app's bundle id. A run of the normal build therefore opens them where the user last left them, and saves their frames to the user's real preferences (`de.habbo656.timetrack`). For default sizes and untouched preferences, run a copy of the app with a bundle id of its own, as `.claude/skills/readme/screenshots.sh` does.

## Snapshot targets

`--snapshot <target> <png>` renders the target and quits; an existing file is replaced, and `-` as `<png>` is the standard output. An unknown target, or one with nothing to show (`away-time` with `--tracking off`), prints `snapshot: no view` and exits with code 1. The options in the last column apply to that target.

| Target | Shows | Options |
| --- | --- | --- |
| `report` | The Report | `--report-period`, `--report-date`, `--activities`, `--summarize`, `--summarize-with-ai`, `--ollama` |
| `report-editor` | The Report's sheet or popup | `--report-editor` (required), `--report-period`, `--report-date`, `--input-text`, `--type-text` |
| `menubar` | The status item button | `--menu-bar-display` |
| `menu-header` | The menu's top item, rendered in a window of its own | `--booked` |
| `input-line` | The Input Line panel | `--input-text` |
| `away-time` | The Away Time dialog after a simulated 25-minute screen lock, sent to the core as lock and unlock events on the pinned clock | `--away-choice`, `--away-cause`, `--input-text`, `--type-text` |
| `meeting` | The Input Line asking about a Teams meeting | `--meeting`, `--input-text` |
| `discard-hint` | The hint after a Time Entry under a minute was discarded: starts the `--input-text` Activity, default "Fix login", and stops it in the same pinned minute | `--input-text` |
| `projects` | The Projects window | `--project` |
| `settings` | The Settings window or one of its dialogs | `--settings-tab`, `--calendar`, `--ollama`, `--summarize-with-ai`, `--export-template`, `--target-hours`, `--overtime-balance`, `--input-text`, `--shortcut-conflict` |
| `introduction` | The introduction | `--introduction`, `--calendar` (step `meetings`), `--shortcut-conflict` |
| `widgets` | All widgets in all their states, in one picture | |

## Options

### Every run

| Option | Effect |
| --- | --- |
| `--now 2026-12-17T15:20:00` | Pins the clock, in the Mac's time zone, for reproducible demo data: the week before and the week up to that moment |
| `--snapshot <target> <png>` | See **Snapshot targets** |
| `--describe-menubar` | Prints icon, title, tooltip and menu as text and quits |
| `--tracking on\|off` | Starts with the demo Time Entry running or stopped. The demo history is seeded into the isolated store, so the menu bar shows the running Time Entry and the Input Line suggests its Activities |
| `--submit "<text>"` | Submits that text to the Input Line at launch (`--submit stop` stops), before the snapshot or `--describe-menubar` |
| `--calendar connected\|denied\|update\|no-calendar` | Connects the simulated calendars, which then are in that state (`denied`: the access was withdrawn; `update`: macOS has to ask again; `no-calendar`: connecting fails). Without it, no calendar is connected. For `report`, `report-editor`, `settings`, `introduction` and `meeting` |
| `--booked on` | Books the running Time Entry until the next half hour, for `--describe-menubar` and `menu-header` |
| `--menu-bar-display icon\|duration\|total` | Sets the initial menu bar display |
| `--render <name>` | Nothing: the app ignores it. `.github/ci/render-windows.sh` marks each instance with it, to end exactly that one |
| `-AppleLanguages "(de)" -AppleLocale de_DE` | Renders in German. Append it, like the next one |
| `-AppleICUForce12HourTime '<true/>'`, `-AppleICUForce24HourTime '<true/>'` | Simulates the system's 12/24-hour setting (`YES` and `1` are silently ignored) |

### Report

| Option | Effect |
| --- | --- |
| `--report-period day\|week\|month` | Picks the Report period |
| `--report-date 2026-12-30` | The Day the Report opens at (default: today) |
| `--activities expanded` | Expands the Activities of all Project cards in its list |
| `--summarize available\|preparing\|off\|ineligible\|failing` | Presses "Summarize" when the Report opens, with a simulated language model in that state |
| `--summarize model` | The same with the real model. The snapshot is taken after 1.5 seconds, so it may show a run in progress |
| `--summarize-with-ai on\|off` | Sets "Summarize with AI" (`off`: "Summarize" writes Plain Lists, whatever the model's state) |
| `--ollama reachable\|cloud\|no-models\|unreachable` | Selects a simulated Ollama in that state (`cloud`: with a cloud model selected). For the `report` tab of `settings` and, with any `--summarize` value, for the Report; that value's state applies only to the Apple model |
| `--ollama real` | Selects the real Ollama; without `--ollama-model`, no model is selected |
| `--ollama-address <address>`, `--ollama-model <name>` | With `--ollama`: replace the default address (an invalid one is ignored) and the selected model, e.g. by a missing one |

`--report-editor` picks the editor, whose Activity `--input-text` replaces:

| Value | Shows |
| --- | --- |
| `edit`, `running`, `create`, `split`, `activity` | That editor |
| `overlap` | An edit refused for overlapping |
| `fill-gaps` | The preview of filling gaps with the limit raised to 60 minutes, since the demo history has only long gaps |
| `day-off` | The dialog for a new Day Off |
| `days-off` | The dialog for an existing period |
| `plan` | The editor of today's first Planned Entry, or of the one `--input-text` names, e.g. `Customer demo`. For an event, as `take-over` |
| `take-over` | The preview of taking that one over; at 15:20, `Customer demo` is ongoing. With `--calendar connected`, also an event, e.g. `Design sync` |

### Input Line, Away Time and Projects

| Option | Effect |
| --- | --- |
| `--input-text "Fix @ac"` | Pre-fills the Input Line to show suggestions, `@` completion or the unknown-Project notice. With `away-time` it fills the new Activity field; for other targets see there |
| `--type-text "@be"` | With `report-editor` or `away-time` (`--away-choice new`): types that at the end of the Activity field, which opens the list of Projects (`App/Shared/ProjectTextField.swift`; a child window, drawn into the picture) |
| `--away-choice last\|new\|existing\|discard` | Pre-selects an option of the Away Time dialog |
| `--away-cause lock\|crash` | `crash` replaces the lock (default) by a crash: the last heartbeat 25 minutes ago and a launch now |
| `--meeting ended\|several` | Simulates one or two Teams meetings that just ended, during the running demo Time Entry, and asks about them. Also without `--snapshot`, to click through it. Shows nothing with `--tracking off`. With `--calendar connected`, two events fit the one meeting (`ended`) and one the first of `several` |
| `--project new\|<name>` | Pre-selects in the Projects window (demo Projects: Acme, Internal, Website and the archived Legacy) |

### Settings and introduction

| Option | Effect |
| --- | --- |
| `--settings-tab general\|tracking\|calendar\|report\|export\|hours` | Picks the tab |
| `--export-template "<text>"` | Replaces the Export Template, e.g. by a faulty one |
| `--target-hours planned\|change\|edit` | With the `hours` tab: plans a change of the Target Hours. `change` and `edit` snapshot the dialog for new ones or for the planned change instead of the window |
| `--overtime-balance set\|change` | With the `hours` tab: sets the Overtime Balance to −3:15 a month ago. `change` snapshots its dialog, whose balance `--input-text` replaces, e.g. by an invalid one |
| `--introduction welcome\|projects\|start\|meetings\|tips` | Picks the step. Also without `--snapshot`, to click through it on an isolated store. The store is empty, as for a new user; `--tracking on\|off` fills it with the demo history |
| `--shortcut-conflict input-source\|other` | With `introduction` (step `start`) or `settings`: pretends that macOS uses the shortcut of the Input Line itself, which shows the notice about it |

## When something goes wrong

- **The binary hangs without writing the PNG** when started directly (seen on the factory runner, whose user does not own the GUI session): launch it through LaunchServices, with an absolute path to a PNG that does not exist yet:
  `timeout 40 open -n -W --stdout <absolute png> build/Build/Products/Debug/Timetrack.app --args --now … --snapshot report -`
- **Symbols in the Report's list by accident:** it shows them under the real mouse pointer, also in a snapshot. Render again.
- **`--now` has no effect:** in zsh, pass the option and its value as two literal words. An unquoted `$VAR` holding both is not split, and the option is silently ignored: without another isolating option, the run is on the real store.
