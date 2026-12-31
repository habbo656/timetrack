# timetrack

Mac app for logging working hours and assigning activities to projects. Core output: a daily summary per project and day: time spent plus a summary of the activities.

## Working with the user

- Resolve ambiguity by asking the user. Every product, tech-stack and design decision is theirs; record the answer (see Knowledge base) so it is asked once.
- When a requirement inflates complexity disproportionately, tell the user and propose simpler alternatives; the user decides.
- Build UI-first: a clickable UI prototype on mock data comes first so the user can verify the experience; real functionality is wired in afterwards.
- Build MVP-first: ship the smallest useful version, then extend. Deferred ideas become GitHub issues labelled `needs-triage`.
- Calendar functions (Timeline, Month, Days Off) work like the Outlook calendar, so that users can operate them intuitively: click selects, dragging or Shift-click selects several Days, double-click on an item edits it, double-click on empty space or dragging over it in the Timeline creates one, dragging an item moves it, dragging its edge resizes it, right-click opens the context menu, a horizontal swipe shows the previous or next period, the Return key opens the selection, the Delete key deletes, ⌘Z undoes. Ask the user before deviating.
- Conversation language is German; all repo documentation is written in English.
- Commit messages and PR titles follow Conventional Commits: `type(scope): summary`, e.g. `feat(report): add Month view (#11)`. Types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `ci`, `build`, `perf`. The scope is optional and names the app area (`report`, `menu-bar`, `input-line`, `away-time`, `calendar`, `projects`, `settings`, `i18n`). The PR title decides the group in the release notes (`docs/agents/release.md`): use the scope `security` for a security fix and `!` (`feat!: …`) for a breaking change.

## Build, run, test

Homebrew tools (`xcodegen`, `gh`) live in `/opt/homebrew/bin`; add it to `PATH` if the shell lacks it.

- **Generate the Xcode project** (after cloning or editing `project.yml`; the `.xcodeproj`, the `Info.plist` and `.entitlements` files are generated and not committed): `xcodegen generate`
- **Build the app:** `xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build build`
- **Run the app:** `open build/Build/Products/Debug/Timetrack.app` (quit a running instance first: `pkill -x Timetrack; pkill -x TimetrackWidgets`; local builds all have the same version, so macOS keeps using the old widget process, and with it the old widget code, until it ends)
- **Test the core:** `swift test` inside `TimetrackCore/`
- **Test the app layer:** `xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build -destination 'platform=macOS,arch=arm64' test`
- **See the UI:** `timeout 20 build/Build/Products/Debug/Timetrack.app/Contents/MacOS/Timetrack --now 2026-12-17T15:20:00 --snapshot report - > <png>` renders a window into a PNG on demo data and quits. A run without `--snapshot`, `--describe-menubar`, `--introduction` or `--now` reads and writes the user's real store.

After adding source files, re-run `xcodegen generate` or the build misses them.

Layout: `App/` is the thin app layer, `TimetrackCore/` a local Swift package with the domain (`TimetrackCore`) and the demo data (`TimetrackDemoData`), `Widgets/` the WidgetKit extension, `AppTests/` the tests of the app layer.

## Read before you start

| Before you | Read |
| --- | --- |
| read or change code in `App/`, `TimetrackCore/` or `Widgets/`, or change the app icon | `docs/agents/architecture.md`: which file does what, and the rules for reading, saving, undoing and migrating the store |
| write or fix a test, add a main window, or check translations, mouse handling or accessibility | `docs/agents/testing.md` |
| render a window, check the menu bar or start the app with options | `docs/agents/snapshots.md`: all targets and options |

## Rules for every user-facing change

- **Unsaved text is never lost silently:** a Project Summary being edited is a draft in `AppStore.summaryDrafts` until it is saved or cancelled; the Projects window (`ProjectsModel`) asks before another selection or closing drops changes (`UnsavedChanges`); a long text in the Settings is a `SettingText`, stored when the editor is left and kept as typed when that fails; the Report's popup for a new entry asks before a click in the Report discards a typed Activity (`ReportWindow`); quitting asks about all of them (`AppDelegate.applicationShouldTerminate`), except the Report's sheets, since macOS does not quit while a sheet is open; an open Input Line keeps its text when it is opened again. Keep new text fields to this.
- **UI language:** every user-facing string is localizable through the String Catalog, with English as the source and default language and German as a translation (more languages may follow).
  - Use `LocalizedStringKey`/`String(localized:)`, never plain `String` literals, for text the user sees; add the German translation in the same change (German UI words: `GLOSSARY.md`).
  - The catalog is `App/Localizable.xcstrings`, maintained by hand: `xcodebuild` does not sync it, so add each new key yourself; CI fails for a missing one.
  - Use `Text(verbatim:)` for text that must not be localized (formatted numbers, separators), since a literal with interpolation passed to `Text` or `.help` becomes a catalog key.
  - Exception: the Markdown export's fixed words (`ExportWords` in `MarkdownExport.swift`) follow the summary language, not the UI language, so they are not in the catalog.
- **Accessibility:** anything clickable is a button or has an accessibility action, with a label that names it; items opened by a double-click use `calendarClicks` or `opensOnDoubleClick` (`App/Report/CalendarClicks.swift`), and what changes away from the keyboard focus is spoken with `VoiceOver.announce`.

## Knowledge base

The agent maintains the repo's knowledge base and keeps it current in the same change that alters the facts:

- **Domain terms** → `GLOSSARY.md`; **decisions and their reasons** → `docs/adr/`. Layout and reading rules: `docs/agents/domain.md`.
- **Conventions and gotchas** an agent cannot discover from the code → this file if every session needs them, else the matching file under **Read before you start**.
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
