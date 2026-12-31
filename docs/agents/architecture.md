# Architecture

Where code lives, and the rules of the store, the widgets and the app icon. Reasons for the decisions: `docs/adr/`.

- `App/`: the thin app layer (SwiftUI and AppKit), one folder per app area; `App/Shared/` serves several of them.
- `TimetrackCore/`: a local Swift package with two libraries.
  - `TimetrackCore`: the domain on SwiftData, with an injected clock. See **Core modules**.
  - `TimetrackDemoData`: only demo data: the demo Projects and demo history of isolated runs (`docs/agents/snapshots.md`), also used for the examples in the widget gallery. It depends on `TimetrackCore`.
- `Widgets/`: the WidgetKit extension. See **Widgets**.
- `AppTests/`: the tests of the app layer. See `docs/agents/testing.md`.

## Core modules

`ProjectBook` holds the store; most files in `TimetrackCore/Sources/TimetrackCore/` extend it with one topic.

| File | Topic |
| --- | --- |
| `ProjectBook.swift` | Opening the store, Projects, saving and fetching, the injected clock |
| `Models.swift`, `Tracking.swift` | The models `Project`, `Activity` and `TimeEntry` |
| `Values.swift` | Copies of the models for views and editors: `ProjectValue`, `ActivityValue`, `TimeEntryValue`, and `ProjectDirectory` with all Projects |
| `StoreSchema.swift`, `StoreSchemaV0.swift`, `StoreSchemaV1.swift` | Versions of the store and their migration (see **Changing the schema**) |
| `HistoryIndex.swift` | The whole history as plain values (see **Reading**) |
| `Tracker.swift` | Starting and stopping, parsing the Input Line |
| `AwayTime.swift`, `AppLaunch.swift` | Away Time after inactivity, lock and sleep; heartbeat and recovery after a crash |
| `Booking.swift` | Booking the running Time Entry until a time: until then nothing stops it by itself |
| `PlannedEntries.swift` | Planned Entries: storing them, and where drag & drop may put them (`docs/adr/0015-planned-time-apart-from-tracked-time.md`) |
| `CalendarEvents.swift` | Calendar Events: the last known ones, which were taken over or hidden, and which fit a meeting |
| `CalendarSync.swift` | Connecting the calendars, which of them are shown, and refreshing their events through the `CalendarProvider` seam, which the app implements with EventKit in `App/Calendar/` and tests fake (`docs/adr/0016-calendar-events-read-through-macos-calendar.md`) |
| `TakingOver.swift` | Taking over a Planned Entry or Calendar Event into the tracked time, with preview |
| `Meetings.swift` | Tracking a meeting while a call uses the microphone, continuing the Activity before it, and what a call means for Away Time |
| `Reminder.swift` | When the no-timer reminder is due |
| `Suggestions.swift` | The Input Line suggestions |
| `ProjectNameCompletion.swift` | Completing the `@` word of a Project, in the Input Line and in editors |
| `Report.swift` | The Report's Days grouped by Project with midnight split, rounding and Project shares, for given Days or a whole Month, and the Project totals over them |
| `TimeEntryEditing.swift` | Correcting Time Entries by hand: change, create, split, merge, delete, also an Activity's on one Day |
| `ActivityEditing.swift` | Correcting Activities by hand: change, merge |
| `TimeEntryDragging.swift` | Where drag & drop in the Timeline may put Time Entries: snapping, limits, free places. Used by `App/Report/TimelineDragging.swift` |
| `GapFilling.swift` | Filling gaps with preview |
| `EditUndo.swift` | Undoing edits by restoring what they changed |
| `WorkingHours.swift` | Target Hours valid from a date, Days Off, the Overtime Balance with its Opening Balance |
| `DaysOffBars.swift` | The layout of Days Off as stacked bars across visible Days |
| `TimelineColumns.swift` | Which blocks of the Timeline are side by side, and how Time Entries lie in front of Planned Entries and Calendar Events |
| `ClockHours.swift` | Which moments the Timeline's 24 clock hours stand for, also on the Days the clocks change. Compute every position with it, never from the time elapsed since the Day's start |
| `TimetrackCalendar.swift` | `Calendar.timetrack`, the calendar the app and the widgets pass to the core. Never use `Calendar.current` for Days and Weeks |
| `TimelineStart.swift` | Where the Timeline opens |
| `HourFormat.swift` | The Timeline's hour labels |
| `PeriodSwipe.swift` | When scrolling sideways changes the Report's period. Fed by `App/Report/PeriodSwipeView.swift` |
| `SRGBColor.swift` | The text colour with enough contrast on a Project's colour. Use it wherever text lies on one |
| `SystemShortcuts.swift` | Whether macOS uses a global shortcut itself. Fed by `App/Shared/GlobalShortcuts.swift` |
| `ProjectSummaries.swift` | Project Summaries with hand edits and outdated detection |
| `Summarizer.swift` | Generating Project Summaries through the `SummaryGenerator` seam, which the app implements with `FoundationModels` in `App/Summaries/` and tests fake. Also the only way to turn the model on or off or to choose another one, since that may end a run or its wait |
| `LanguageModelSource.swift` | The stored choice between Apple Intelligence and Ollama, with Ollama's address and model |
| `Ollama.swift`, `OllamaAddress.swift` | Ollama's API and its `SummaryGenerator`, through the `OllamaConnection` seam, which the app implements with `URLSession` in `App/Summaries/` and tests fake; what counts as an address (`docs/adr/0017-ollama-as-an-alternative-language-model.md`) |
| `MarkdownExport.swift` | The Markdown export |
| `ExportTemplate.swift` | The export's template language (`docs/adr/0008-own-template-language-for-the-export.md`). Explain a new variable in `ExportTemplateHelp` in `App/Settings/ExportSettings.swift` |
| `Settings.swift` | The stored settings. Each setting's default is defined once, where `ProjectBook` reads it; the app copies them into `AppSettings` (`App/Settings/`), which defines only the menu bar display's |
| `WidgetSnapshot.swift` | What the widgets show as time passes (see **Widgets**) |

## The store

### Reading

Never read `ProjectBook.timeEntries` in a query the app repeats: it loads the whole history. Fetch a period with `timeEntries(from:to:)` or a few with `fetchTimeEntries(_:by:limit:)`. What needs the whole history (the Overtime Balance, recent use, undo) reads the plain values in `historyIndex`, which every `save()` keeps up to date, so store changes only through it. `LargeHistoryTests` measures this with 10,000 Time Entries.

### Saving

Every change that saves can fail.

- **In the app**, run it through `AppStore.attempt`, which tells the user (`HintController`) and returns whether it succeeded, so that a dialog can stay open.
- **In the core**, `save()` throws and rolls the store back; wrap a command that also changes state outside the store (`away`, `reminder`) in `restoringStateOnFailure`. Several changes that must be stored together or not at all go into `savingOnce`. Read with `fetch(_:)`, which logs a failure.
- **Tests** set `simulatedSaveFailure`.

### Showing and undoing changes

`ProjectBook` is not observable.

- Every history change in the app goes through `AppStore`, which counts it in `historyRevision`: `editHistory` for edits, also of Project Summaries; `editWorkingHours` for Target Hours, Days Off and the balance's start date with its Opening Balance. The `Summarizer` and `CalendarSync` report through their `onChange`. A view that shows Activities, Time Entries, Planned Entries, Calendar Events, working hours or Project Summaries must depend on `historyRevision`, or it stays stale.
- Both register the edit with the Report's undo (`AppStore.undoManager`) under the `undoName` they are given, the action's name in the Edit menu; `nil` for what cannot be undone (Project Summaries, Target Hours, the balance's start).
- `ProjectBook.recordingUndo` compares all Time Entries, Activities, Days Off, Planned Entries and decisions about Calendar Events, and the booking, before and after the edit, so a new kind of edit of these needs no undo of its own; one of anything else must extend `EditUndo`.
- Views and editors keep the value types (`TimeEntryValue`, `ActivityValue`, `PlannedEntryValue`) and look the model up by id, since a deleted SwiftData model must not be read. The Away Time dialog is the exception: it lists live Activities, which is safe because the Report refuses edits while the dialog waits (`AppStore.requestEdit`).

### Changing the schema

The `@Model` classes are the store's schema (`StoreSchema.swift`, `docs/adr/0011-versioned-store-schema.md`). Any change to their stored properties needs a new version as soon as the present one is released:

1. Copy the present models, nested, into a frozen `StoreSchemaV<n>` like `StoreSchemaV0.swift`.
2. Let a new `StoreSchemaV<n+1>` list the app's models.
3. Add both the version and a stage to `StoreMigrationPlan` (`.lightweight` for new optional properties or models, else `.custom`).
4. Add a store written by the release's own code to `TimetrackCore/Tests/TimetrackCoreTests/Stores` and to `StoreMigrationTests`. Check out the release's tag in a worktree; demo data only; one file, after `PRAGMA wal_checkpoint(TRUNCATE)`.

Never change a frozen version or a stored fixture.

## Widgets

- `Widgets/` is the WidgetKit extension. Its views, content types and links (`WidgetLink`, the `timetrack://` URLs a click opens) live in `App/Widgets/`, compiled into the app too for the `widgets` snapshot.
- The app writes their content into a file (`WidgetUpdater`, `docs/adr/0010-widgets-read-a-file-written-by-the-app.md`), not in isolated runs. The widgets compute from it what to show as time passes (`WidgetSnapshot.swift` in the core), so a change to how the Report counts today must be made there too.
- The file's folder is the only one outside the containers that the app may write and the extension may read: its path is in `WidgetFile` and in both entitlements in `project.yml`.
- The extension must stay sandboxed, or macOS does not load it.
- A real widget is offered in the gallery (right-click the Desktop › Edit Widgets) once the app was started. Every build of the app on the Mac registers its own copy under the same bundle id, so delete extra builds, and a click may reach whichever instance is running.
- Local builds all have the same version, so macOS keeps using the old widget process, and with it the old widget code, until it ends: `pkill -x TimetrackWidgets`.

## App icon

`App/AppIcon.icon` is an Icon Composer document (layered SVGs plus `icon.json`), with fills for the light, dark and tinted system appearances; macOS picks the one to show. Edit it in Icon Composer or by hand, and check every appearance (one `--rendition` per run):

```sh
"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" App/AppIcon.icon \
  --export-image --output-file <png> --platform macOS \
  --rendition Default|Dark|TintedLight|TintedDark|ClearLight|ClearDark --width 512 --height 512 --scale 1
```
