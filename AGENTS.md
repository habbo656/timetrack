# timetrack

Mac app for logging working hours and assigning activities to projects. Core output: a daily summary per project and day: time spent plus a summary of the activities.

## Working with the user

- Resolve ambiguity by asking the user. Every product, tech-stack and design decision is theirs; record the answer (see Knowledge base) so it is asked once.
- When a requirement inflates complexity disproportionately, tell the user and propose simpler alternatives; the user decides.
- Build UI-first: a clickable UI prototype on mock data comes first so the user can verify the experience; real functionality is wired in afterwards.
- Build MVP-first: ship the smallest useful version, then extend. Deferred ideas become GitHub issues labelled `needs-triage`.
- Calendar functions (Timeline, Month, Days Off) work like the Outlook calendar, so that users can operate them intuitively: click selects, dragging or Shift-click selects several Days, double-click on an item edits it, double-click on empty space or dragging over it in the Timeline creates one, dragging an item moves it, dragging its edge resizes it, right-click opens the context menu, a horizontal swipe shows the previous or next period, the Delete key deletes, ⌘Z undoes. Ask the user before deviating.
- Conversation language is German; all repo documentation is written in English.
- Commit messages and PR titles follow Conventional Commits: `type(scope): summary`, e.g. `feat(report): add Month view (#11)`. Types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `ci`, `build`, `perf`. The scope is optional and names the app area (`report`, `menu-bar`, `input-line`, `away-time`, `projects`, `settings`, `i18n`). The PR title decides the group in the release notes (`docs/agents/release.md`): use the scope `security` for a security fix and `!` (`feat!: …`) for a breaking change.

## Build, run, test

Homebrew tools (`xcodegen`, `gh`) live in `/opt/homebrew/bin`; add it to `PATH` if the shell lacks it.

- **Generate the Xcode project** (after cloning or editing `project.yml`; the `.xcodeproj` and `App/Info.plist` are generated and not committed): `xcodegen generate`
- **Build the app:** `xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build build`
- **Run the app:** `open build/Build/Products/Debug/Timetrack.app` (quit a running instance first: `pkill -x Timetrack`)
- **Test the core:** `swift test` inside `TimetrackCore/`
- **See the UI** (the agent has no screen-recording permission): `timeout 20 build/Build/Products/Debug/Timetrack.app/Contents/MacOS/Timetrack --now 2026-12-17T15:20:00 --snapshot report <png>` renders a window into a PNG from inside the app and quits. `--now` pins the clock for reproducible mock data; `--report-period day|week|month` picks the Report period, `--report-date 2026-12-30` the Day it opens at (default: today). Append `-AppleLanguages "(de)" -AppleLocale de_DE` to render in German. Append `-AppleICUForce12HourTime '<true/>'` or `-AppleICUForce24HourTime '<true/>'` to simulate the system's 12/24-hour setting (`YES` and `1` are silently ignored). Snapshot targets: `report`, `menubar` (the status item button), `menu-header` (the menu's top item, rendered in a window of its own), `input-line` (the Input Line panel; `--input-text "Fix @ac"` pre-fills it to show suggestions, `@` completion or the unknown-Project notice), `away-time` (the Away Time dialog after a simulated 25-minute screen lock, sent to the core as lock and unlock events on the pinned clock; `--away-choice last|new|existing|discard` pre-selects an option, `--away-cause crash` replaces the lock by a crash: the last heartbeat 25 minutes ago and a launch now, `--input-text` fills the new Activity field), `report-editor` (the Report's sheet or popup; `--report-editor edit|running|create|split|activity|overlap|fill-gaps|day-off|days-off` picks it, `overlap` being an edit refused for overlapping, `fill-gaps` the preview of filling gaps with the limit raised to 60 minutes, since the mock history has only long gaps, `day-off` the dialog for a new Day Off and `days-off` the one for an existing period; `--input-text` replaces its Activity), `discard-hint` (the hint after a Time Entry under a minute was discarded: starts the `--input-text` Activity, default "Fix login", and stops it in the same pinned minute), `projects` (`--project new|<name>` pre-selects), `settings` (`--settings-tab general|tracking|report|export|hours`; `--export-template "<text>"` replaces the Export Template, e.g. by a faulty one; `--target-hours planned|change|edit`, with the `hours` tab, plans a change of the Target Hours, and `change` and `edit` snapshot the dialog for new ones or for the planned change instead of the window; `--overtime-balance set|change`, with the `hours` tab, sets the Overtime Balance to −3:15 a month ago, and `change` snapshots its dialog, whose balance `--input-text` replaces, e.g. by an invalid one). `--type-text "@be"`, with `report-editor` or `away-time` (`--away-choice new`), types that at the end of the Activity field, which opens the list of Projects (`App/Shared/ProjectTextField.swift`; a child window, drawn into the picture). `--summarize available|preparing|off|ineligible|failing` presses "Summarize" when the Report opens, with a simulated language model in that state; `--summarize model` uses the real one (the snapshot is taken after 1.5 seconds, so it may show a run in progress). `--tracking on|off` starts with the mock Time Entry running or stopped (the mock history is seeded into the isolated store, so the menu bar shows the running Time Entry and the Input Line suggests its Activities); `--submit "<text>"` submits that text to the Input Line at launch (`--submit stop` stops), before the snapshot or `--describe-menubar`; `--menu-bar-display icon|duration|total` sets the initial menu bar display. `--describe-menubar` prints icon, title, tooltip and the menu as text and quits: the only way to check the menu, which cannot be snapshotted. Add new window names to `AppDelegate.takeSnapshot` as UI tickets add windows. If the binary started directly hangs without writing the PNG (seen on the factory runner, whose user does not own the GUI session), launch it through LaunchServices instead: `timeout 40 open -n -W build/Build/Products/Debug/Timetrack.app --args --now … --snapshot report <absolute png>`. In zsh, pass `--now` and its value as two literal words: an unquoted `$VAR` holding both is not split and the option is silently ignored. After adding source files, re-run `xcodegen generate` or the build misses them. Runs with `--snapshot`, `--describe-menubar` or `--now` use an isolated in-memory store and do not watch idle time, lock or sleep (`AwayMonitor`; the pinned clock does not match the system idle time), show no no-timer reminder notifications, record no heartbeat, skip crash recovery at launch and never change the system login items; a plain run reads and writes the real store in Application Support (docs/adr/0006).

Layout: `App/` is the thin app layer; `TimetrackCore/` is a local Swift package with the `TimetrackCore` library (domain on SwiftData, Phase 2; `ProjectBook` holds the store: Projects, Activities and Time Entries with starting and stopping (`Tracker.swift`), when the no-timer reminder is due (`Reminder.swift`), the Input Line suggestions (`Suggestions.swift`), the Report's Days grouped by Project with midnight split, rounding and Project shares, for given Days or a whole Month (`Report.swift`), correcting Time Entries (change, create, split, merge, delete, also an Activity's on one Day; `TimeEntryEditing.swift`) and Activities (change, merge; `ActivityEditing.swift`) by hand, where drag & drop in the Timeline may put Time Entries (snapping, limits, free places; `TimeEntryDragging.swift`, used by `App/Report/TimelineDragging.swift`), filling gaps with preview (`GapFilling.swift`), undoing edits by restoring what they changed (`EditUndo.swift`), Target Hours valid from a date, Days Off and the Overtime Balance with its Opening Balance (`WorkingHours.swift`), the layout of Days Off as stacked bars across visible Days (`DaysOffBars.swift`), the Timeline's hour labels (`HourFormat.swift`), where the Timeline opens (`TimelineStart.swift`), when scrolling sideways changes the Report's period (`PeriodSwipe.swift`, fed by `App/Report/PeriodSwipeView.swift`), Project Summaries with hand edits and outdated detection (`ProjectSummaries.swift`) and their generation through the `SummaryGenerator` seam (`Summarizer.swift`; the app implements it with `FoundationModels` in `App/Summaries/`, tests fake it), the Markdown export (`MarkdownExport.swift`) with its template language (`ExportTemplate.swift`, docs/adr/0008; explain a new variable in `ExportTemplateHelp` in `App/Settings/ExportSettings.swift`), the stored settings (`Settings.swift`) and the injected clock) and the `TimetrackMockData` library (mock data for the Phase 1 UI prototype).

Gotcha: `ProjectBook` is not observable. Every history change in the app goes through `PrototypeStore` (`editHistory` for edits, also of Project Summaries, `editWorkingHours` for Target Hours, Days Off and the balance's start date with its Opening Balance; the `Summarizer` reports through its `onChange`), which counts it in `historyRevision`; a view that shows Activities, Time Entries, working hours or Project Summaries must depend on it, or it stays stale. Both register the edit with the Report's undo (`PrototypeStore.undoManager`) under the `undoName` they are given, the action's name in the Edit menu; `nil` for what cannot be undone (Project Summaries, Target Hours, the balance's start). `ProjectBook.recordingUndo` compares all Time Entries, Activities and Days Off before and after the edit, so a new kind of edit of these needs no undo of its own; one of anything else must extend `EditUndo`. Views and editors keep the value types (`MockTimeEntry`, `MockActivity`) and look the model up by id, since a deleted SwiftData model must not be read. The Away Time dialog is the exception: it lists live Activities, which is safe because the Report refuses edits while the dialog waits (`PrototypeStore.requestEdit`).

UI language: every user-facing string is localizable through the String Catalog, with English as the source and default language and German as a translation (more languages may follow). Use `LocalizedStringKey`/`String(localized:)`, never plain `String` literals, for text the user sees; add the German translation in the same change. The catalog is `App/Localizable.xcstrings`, maintained by hand: `xcodebuild` does not sync it, so add each new key yourself (German UI words: `GLOSSARY.md`). Exception: the Markdown export's fixed words (`ExportWords` in `MarkdownExport.swift`) follow the summary language, not the UI language, so they are not in the catalog. Use `Text(verbatim:)` for text that must not be localized (formatted numbers, separators), since a literal with interpolation passed to `Text` or `.help` becomes a catalog key.

App icon: `App/AppIcon.icon` is an Icon Composer document (layered SVGs plus `icon.json`), with fills for the light, dark and tinted system appearances; macOS picks the one to show. Edit it in Icon Composer or by hand, and check every appearance with `"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" App/AppIcon.icon --export-image --output-file <png> --platform macOS --rendition Default|Dark|TintedLight|TintedDark|ClearLight|ClearDark --width 512 --height 512 --scale 1`.

Gotcha: an agent can check mouse handling by posting `NSEvent`s to the Report window from temporary code in `AppDelegate.takeSnapshot`, but the window must be active: in an inactive one, drags on empty space do not start, while buttons and drags on blocks work. Scroll events come from `CGEvent(scrollWheelEvent2Source:…)` with field 51 set to the window number, posted with `NSApp.postEvent`; they carry no usable `locationInWindow`, so replace its getter in the temporary code. `DebugSnapshot.capture` quits the app after one picture.

Gotcha: inside Swift Testing's `#expect`, write predicates as closures (`contains { $0.isEdited }`), not key paths (`contains(where: \.isEdited)`): the macro expansion fails to compile with a spurious "call can throw" error.

## Knowledge base

The agent maintains the repo's knowledge base and keeps it current in the same change that alters the facts:

- **Domain terms** → `GLOSSARY.md`; **decisions and their reasons** → `docs/adr/`. Layout and reading rules: `docs/agents/domain.md`.
- **Conventions and gotchas** an agent cannot discover from the code → this file.
- **Specs and tickets** → the issue tracker below.

## Agent skills

### Issue tracker

GitHub Issues on `habbo656/timetrack` via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical labels, unchanged (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Software factory

GitHub Actions implements `ready-for-agent` tickets and opens pull requests. See `docs/agents/factory.md`.

### Releases

The maintainer publishes a GitHub release tagged `vX.Y.Z`; GitHub Actions attaches the DMG. Version and build number come from the tag and the Git history, never from a file. See `docs/agents/release.md`.

### README

`README.md` addresses potential users of the app. The `readme` skill (`.claude/skills/readme/`) recreates or updates it, screenshots included; use it when a change alters a core feature, a permission, a requirement or the installation.

### Domain docs

Single-context: one `GLOSSARY.md` plus `docs/adr/` at the repo root. See `docs/agents/domain.md`.
