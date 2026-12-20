# Spec: Timetrack MVP

Status: ready-for-agent

## Problem Statement

I need to log my working hours and attribute what I do to Projects, with as little friction as possible while I work. Existing tools either demand too much clicking, keep counting while I am away from the Mac, or leave me to write the per-project summary of my day by hand. At the end of a day or week I need, per Day and per Project, how much time I spent and a concise summary of what I did, and I need to see my tracked time against my Target Hours.

## Solution

Timetrack is a native macOS menu bar app. A global shortcut opens a Spotlight-like input line where I type an Activity, optionally with `@Project`; pressing Enter starts tracking it. Tracking stops automatically when I am inactive or the Mac is locked, sleeps or shuts down, and when I come back the app asks what to do with the Away Time. A menu bar icon shows whether tracking is on. A Report window shows Day, Week or Month: a view-only Timeline of my Time Entries plus a side panel grouped by Day and Project with rounded durations, my Activities, and Project Summaries written as bullet points by the on-device Apple Foundation Model. It shows tracked time against Target Hours and my Overtime Balance, and copies the period as Markdown. All data stays on the Mac.

## User Stories

### Quick entry

1. As a user, I want a global shortcut (default ⌃⌥Space, configurable) that opens an input line from any app, including full-screen apps, so that I can log an Activity without leaving my work.
2. As a user, I want the input line to appear as a floating, centred field like Spotlight, so that it feels instant and familiar.
3. As a user, I want to type a free-text description and press Enter to start tracking it, so that starting work takes one line.
4. As a user, I want to write `@Project` anywhere in the line to assign a Project, so that I don't need a separate picker.
5. As a user, I want `@` to autocomplete from my Project list, so that I type Project names quickly and correctly.
6. As a user, I want an unknown `@Project` to show a notice instead of creating a Project, so that typos don't pollute my Project list.
7. As a user, I want to start an Activity without a Project, so that the input never blocks me.
8. As a user, I want up to 8 suggestions of previous Activities (description plus Project) while typing, matched by substring on description and Project name, most recently used first, so that I can resume recurring work in a keystroke.
9. As a user, I want to pick a suggestion with the arrow keys and Enter, so that I never need the mouse.
10. As a user, I want the empty input line to show the running Activity as a grey placeholder, so that I know what is tracking right now.
11. As a user, I want Esc or a click outside to close the input line without changes, so that opening it by accident is harmless.
12. As a user, I want entering the same description with the same Project to continue the existing Activity rather than create a duplicate, so that my history stays clean.
13. As a user, I want to type `stop` in the input line to stop tracking, so that stopping is as fast as starting.

### Tracking

14. As a user, I want tracking to start as soon as I submit an Activity, so that no time is lost.
15. As a user, I want starting a new Activity to end the running Time Entry automatically, so that at most one timer ever runs.
16. As a user, I want to stop tracking via the menu bar menu, via a separate configurable shortcut, or via `stop`, so that I can stop however suits the moment.
17. As a user, I want tracking to stop when I have been inactive for a configurable threshold (default 10 minutes), with the Time Entry ending at my last input rather than at detection time, so that idle minutes are never counted as work.
18. As a user, I want tracking to stop the moment the screen locks, so that time away is never counted as work.
19. As a user, I want sleep, shutdown and app crashes treated the same way as a lock, so that every way of leaving is handled consistently.
20. As a user, I want Away Time shorter than a configurable threshold (default 5 minutes) after a lock or sleep to be assigned automatically to the running Activity without a dialog, so that a quick coffee break doesn't interrupt me.
21. As a user, when I return after longer Away Time, I want a dialog asking whether to assign it to the last Activity, to a new Activity, to a chosen existing Activity, or to discard it, so that I decide what that time was.
22. As a user, I want the Activity I assign the Away Time to to keep tracking afterwards (the last Activity when I discard), with an extra option "stop tracking", so that I'm back at work in one decision.
23. As a user, I want the Away Time to end at the moment I return, and the time until I answer the dialog to count towards the Activity I choose, so that the record matches when I actually resumed.
24. As a user, I want the Away Time dialog to stay open and come to the front until I answer, so that I can't lose track of unassigned time.
25. As a user, after a restart or crash, I want the dialog to ask about the Away Time since the app last ran, so that shutdowns don't create silent gaps or inflated entries.
26. As a user, I want a notification when I have been active for 10 minutes without a running timer, repeated every 30 minutes, both configurable and switchable off, so that I don't forget to track.
27. As a user, I want that notification to have a "Start" action that opens the input line, so that I can react immediately.

### Menu bar

28. As a user, I want a menu bar icon that shows whether tracking is on or off, so that I see my status at a glance.
29. As a user, I want the menu bar to show only the icon by default, with optional display of the running Time Entry's duration or today's total in settings, so that my menu bar doesn't get crowded.
30. As a user, I want a tooltip on the icon showing the Activity, Project, running duration and today's total (or "Not tracking" plus today's total), so that I get details without clicking.
31. As a user, I want the menu to show the running Activity, its Project and today's total, plus entries to stop tracking, open the input line, open the Report, manage Projects and open Settings, so that everything is reachable from one place.
32. As a user, I want the app to have no Dock icon, so that it stays out of my way.
33. As a user, I want the app to start at login (default on, configurable), so that tracking is always available.

### Projects

34. As a user, I want to create Projects with a name and a colour, so that my Activities can be grouped and recognised in the Timeline.
35. As a user, I want to rename Projects and change their colour, so that the list stays accurate.
36. As a user, I want to archive a Project, so that it disappears from autocomplete but stays in my history and Reports.
37. As a user, I want to unarchive a Project, so that I can resume old work.
38. As a user, I want to delete a Project only while it has no Time Entries, so that I can't destroy tracked history by accident.

### Report: layout and navigation

39. As a user, I want a Report window with Day, Week and Month views, defaulting to Week, so that I review my time at the granularity I need.
40. As a user, I want to navigate to the previous and next period and jump back to today, so that I can review any time range.
41. As a user, I want the Week to run Monday to Sunday, with an option to hide the weekend, so that it matches my working week.
42. As a user, I want the Day and Week views to show a Timeline on the left, with each Time Entry as a block coloured by its Project (grey without a Project) and labelled with the Activity description, so that I see how my day actually went.
43. As a user, I want the Timeline to scroll vertically and open scrolled to the current time, so that the relevant hours are visible.
44. As a user, I want the running Time Entry shown as a highlighted block whose length reflects the moment the view was opened or last refreshed (it doesn't grow live), so that I see it without a constantly moving display.
45. As a user, I want the Month view to be a month grid where each day shows its tracked time and coloured bars for the Project shares, so that I get an overview of the whole month.
46. As a user, I want clicking a day in the Month view to open that Day, so that I can drill down.
47. As a user, I want a side panel listing the visible period grouped by Day and, within each Day, by Project, with the rounded duration and the Project Summary, so that I have the output I need for reporting.
48. As a user, I want each Project group to list its Activities with their summed, unrounded durations, so that I can verify my input against the Project Summary.
49. As a user, I want Activities to expand into their individual Time Entries with start and end times, so that I can find and fix mistakes.
50. As a user, I want tracked time versus Target Hours, the difference, and my Overtime Balance shown at the top of the panel, so that I know where I stand.
51. As a user, I want Activities without a Project grouped under "No Project", so that nothing tracked goes missing from the Report.

### Report: editing Time Entries

52. As a user, I want to double-click a Time Entry block (or the Time Entry in the side panel) to open an edit dialog, so that I can correct it.
53. As a user, I want to change a Time Entry's start and end time, so that I can fix forgotten stops or late starts.
54. As a user, I want to reassign a Time Entry to another Activity, using the same syntax as the input line, so that a single wrongly assigned interval can be fixed.
55. As a user, I want to split a Time Entry at a chosen time into two, so that I can record that I switched work without tracking it.
56. As a user, I want to merge a Time Entry with a directly adjacent one, so that accidental splits can be undone.
57. As a user, I want to delete a Time Entry, so that wrong records disappear.
58. As a user, I want to double-click an empty spot in the Timeline to create a Time Entry there (default 30 minutes) with a popup using the input line syntax, so that I can add time I forgot to track.
59. As a user, I want the same edit actions available from a context menu on a block, so that I can reach them quickly.
60. As a user, I want any edit that would make Time Entries overlap to be refused with a notice naming the conflicting Time Entry, so that my data never contradicts itself and nothing changes silently.
61. As a user, I want to change the running Time Entry's start but not its end, so that the running timer stays consistent.
62. As a user, I want to rename an Activity or change its Project and have it apply to all its Time Entries, so that I fix a typo once.
63. As a user, when a rename makes an Activity identical to an existing one, I want to be asked whether to merge them, so that duplicates don't arise silently.
64. As a user, I want an Activity to disappear automatically once its last Time Entry is deleted, so that suggestions don't offer dead entries.

### Project Summaries

65. As a user, I want a "Summarize" button that generates Project Summaries for every Day and Project in the visible period that has none or whose summary is outdated, so that I get my reporting text in one click.
66. As a user, I want Project Summaries written as bullet points, generated by the on-device Apple Foundation Model from the Activity descriptions and durations, so that the text is concise and my data stays private.
67. As a user, I want Project Summaries saved, so that they don't change or need regenerating every time I open the Report.
68. As a user, I want to edit a Project Summary by hand, so that I can polish the wording.
69. As a user, I want "Summarize" to never overwrite a Project Summary I edited by hand, and to regenerate it only when I explicitly ask for that one, so that my corrections are safe.
70. As a user, I want a Project Summary marked as outdated when its Time Entries change after it was generated, with an option to regenerate it, so that I know when the text no longer matches.
71. As a user, I want "No Project" groups to get a Project Summary too, so that all tracked time is described.
72. As a user, I want to choose the Project Summary language (English or German, default English) in settings, so that the text fits where I use it.
73. As a user, I want to edit the Summary Prompt in settings and reset it to the default, so that I can tune how summaries are written.
74. As a user, I want editing the Summary Prompt to leave existing Project Summaries untouched (not marked outdated), so that changing the prompt doesn't flood me with outdated markers.
75. As a user, while the model is still being prepared, I want to see "Model is being prepared…" with generation starting automatically once it is ready, and a cancel option that falls back to the plain list, so that I'm never stuck.
76. As a user, when Apple Intelligence is off or the device is not eligible, I want a plain bullet list of Activity descriptions with durations plus a notice explaining why, so that I always get a usable summary.

### Working hours

77. As a user, I want to set Target Hours per weekday (default Monday to Friday 8 h, Saturday and Sunday 0), so that the app knows how much I intend to work.
78. As a user, I want to mark a Day as a Day Off (vacation, holiday, sick), setting its Target Hours to zero, so that my Overtime Balance stays correct.
79. As a user, I want my Overtime Balance computed since a start date I choose, so that it matches my employer's accounting.
80. As a user, I want all Time Entries, including those without a Project, to count as working time, and untracked time not to, so that the rule is simple and predictable.

### Rounding

81. As a user, I want durations rounded per Project per Day to a configurable grid (1, 5, 6, 10, 15, 30 or 60 minutes; default 15), rounding to the nearest step, so that my Report matches common timesheet practice.
82. As a user, I want the Day total, tracked-versus-target and Overtime Balance computed from the rounded per-Project values, so that all numbers add up.
83. As a user, I want Activities and Time Entries shown unrounded, so that I can check my raw input.
84. As a user, I want Time Entries always stored to the minute, so that changing the rounding grid never loses information.
85. As a user, I want a Time Entry spanning midnight to count towards both Days, split at midnight, so that each Day's total is correct.

### Export

86. As a user, I want a "Copy" button that copies the visible Report period as Markdown (per Day: tracked versus target; per Project: rounded duration and Project Summary; no individual Activities), so that I can paste it into my timesheet or an email.

### Settings and data

87. As a user, I want one Settings window for shortcuts, inactivity and short-Away-Time thresholds, reminder timings, rounding grid, summary language, Summary Prompt, Target Hours, Overtime Balance start date, menu bar display, weekend visibility and launch at login, so that everything is configurable in one place.
88. As a user, I want all data stored locally on my Mac only, so that my work log stays private.
89. As a user, I want the data in the standard Application Support location so Time Machine backs it up, so that I don't need a separate backup feature.

## Implementation Decisions

### Delivery order: UI first

- **Phase 1, UI prototype:** every screen built in the real app target on mock data with no real functionality behind it: menu bar icon and menu with tooltip, quick-entry panel with suggestions and `@Project` autocomplete, Away Time dialog, Report window (Day, Week, Month; Timeline; side panel), Time Entry edit dialog and create popup, Project management, Settings. The user clicks through it and confirms the experience before any functionality is wired in.
- **Phase 2, functionality:** `TimetrackCore` built test-first, then the app layer swaps mock data for the core and the real system integrations.

### Platform and build (ADR 0001–0003)

- Native Swift and SwiftUI, a menu-bar-only app (no Dock icon, `LSUIElement`), macOS 27+, Apple Silicon only.
- App name "Timetrack", bundle ID `de.habbo656.timetrack`. Signed "to run locally" at first; switch to a free personal team only if notifications or launch at login require it.
- The Xcode project is generated with XcodeGen from a checked-in `project.yml`; the `.xcodeproj` is not committed.
- Persistence: SwiftData, local only, no sync, in the standard Application Support store.
- Third-party dependency: `KeyboardShortcuts` (Sindre Sorhus) for global shortcut registration and the recorder control in Settings. No others planned.

### Modules

- **`TimetrackCore`** (local Swift package, no UI, no direct macOS system APIs): owns the SwiftData models and all domain behaviour. Its public API is the primary test seam (Seam A):
  - **Commands:** submit input line text (Activity with optional `@Project`, or `stop`); resolve Away Time (assign to last, new or chosen Activity, or discard; choose what tracks next or stop); edit Time Entries (change start/end, reassign Activity, split, merge adjacent, delete, create); rename an Activity or change its Project (with merge confirmation); manage Projects (create, rename, recolour, archive, unarchive, delete when empty); set or clear Day Off; update settings; set or edit Project Summaries.
  - **System events:** user input observed at a time; screen locked and unlocked; sleep and wake; app launched (with the last-known running state, to detect crash or shutdown gaps).
  - **Queries:** running Time Entry; pending Away Time; whether a no-timer reminder is due; input line suggestions for typed text; Report for a period (Day, Week, Month) with per Day per Project rounded durations, Activities with unrounded durations, Time Entries, Project Summaries with outdated or edited state, tracked versus target, Overtime Balance; Markdown export of a period.
  - **Time** is injected through a clock dependency, never read from the system inside the core.
- **Summary generation** (Seam B): a narrow interface that takes the Summary Prompt, the language and a Project's Activities with durations, and returns bullet points; it also reports availability (available, preparing, unavailable with reason). The app implements it with the `FoundationModels` framework (`SystemLanguageModel` availability distinguishes "model not ready", "Apple Intelligence not enabled" and "device not eligible"). The core owns prompt assembly (instruction plus appended data and language), the fallback plain list, outdated detection and protection of hand-edited summaries.
- **App layer** (thin): translates macOS signals into core events and renders core state.
  - Inactivity is detected by polling system idle time; the event carries the last-input time so the core ends the Time Entry retroactively.
  - Screen lock/unlock and sleep/wake come from workspace and distributed notifications.
  - Menu bar uses an `NSStatusItem` (needed for the tooltip), with a SwiftUI menu.
  - Quick entry is a floating non-activating panel shown above full-screen apps.
  - Reminders use user notifications with a "Start" action.
  - Launch at login uses the system login item service.

### Domain rules (see GLOSSARY.md)

- At most one running Time Entry. Starting an Activity ends the running Time Entry at that moment.
- An Activity is identified by description plus Project (Project optional). Submitting an existing combination reuses that Activity. An Activity with no remaining Time Entries is removed.
- Time Entries never overlap. Edits that would cause overlap are rejected with the conflicting Time Entry identified. The running Time Entry's end cannot be edited.
- Inactivity: when idle time exceeds the threshold (default 10 min), the running Time Entry ends at the last input. Lock, sleep, shutdown and crash end it at the moment of the event (for crash or shutdown: at the last persisted heartbeat or state).
- Away Time runs from that end to the user's return. If it is shorter than the short-Away-Time threshold (default 5 min) and the stop was caused by lock or sleep, the core extends the running Time Entry over it without asking. Otherwise it becomes pending Away Time awaiting resolution. Resolution assigns the interval and starts the chosen next Activity from the return moment, so the time spent answering counts towards it.
- No-timer reminder: due after 10 minutes of user activity with nothing running, then every 30 minutes, both configurable, switchable off.
- Rounding happens only for per-Project-per-Day totals, to the nearest grid step (grid 1/5/6/10/15/30/60, default 15). The Day total, tracked versus target and Overtime Balance derive from those rounded values. Storage is always to the minute.
- Days are local calendar days. Time Entries crossing midnight are split at midnight for reporting only.
- Target Hours are per weekday (default Mon–Fri 8 h, Sat/Sun 0). A Day Off has Target Hours 0. Overtime Balance is the sum of (rounded tracked time − Target Hours) over all Days since the configured start date.
- A Project Summary belongs to one Project (or "No Project") on one Day and records whether it was edited by hand and the state of the Time Entries it was generated from, to detect outdatedness. "Summarize" fills missing and outdated, non-edited summaries for the visible period. Changing the Summary Prompt marks nothing outdated.
- Input line syntax: free text; `@Name` anywhere selects an existing, non-archived Project (case-insensitive match); an unknown `@Name` is an error shown inline; the literal `stop` stops tracking. Suggestions match substrings of description and Project name, ordered by most recent use, at most 8.

### Report UI

- Window with a Day/Week/Month switch (default Week), previous/next/today navigation, Timeline left and summary side panel right.
- The Timeline is view-only in the MVP. Editing happens in a dialog (double-click a block) and via a context menu. Double-clicking empty space opens a create popup (default 30 min). Blocks are coloured by Project and are not refreshed live; the running block reflects the time the view was opened or refreshed.
- Month view is a month grid with per-day tracked time and Project share bars; clicking a day opens the Day view.

## Testing Decisions

- **Good tests exercise external behaviour through a seam**, not internals: drive `TimetrackCore` with commands and system events at controlled clock times, then assert on its queries (running Time Entry, pending Away Time, Report contents, export text). Tests survive refactors of the internals.
- **Seam A, the `TimetrackCore` public API**, carries all domain tests, written test-first with `/tdd` in Swift Testing and run with `swift test`. Covered: input line parsing and Activity reuse, single-timer rule, inactivity with retroactive end, lock/sleep/crash, short-Away-Time auto-assignment, Away Time resolution paths, reminder due logic, all six Time Entry edits including overlap rejection, Activity rename/merge and auto-removal, Project lifecycle rules, midnight split, rounding grids, tracked versus target, Day Off, Overtime Balance, Report grouping, Markdown export.
- Persistence is exercised through Seam A using an in-memory SwiftData store; there is no separate repository abstraction.
- **Seam B, summary generation**, is replaced by a fake in tests, covering prompt assembly, fallback list for each unavailability reason, preparing state, outdated detection, and protection of hand-edited summaries. The real Foundation Model output is not tested automatically.
- The app layer and UI are verified manually by the user (Phase 1 prototype review, then end-to-end use).
- Prior art: none yet; this spec starts the codebase.

## Out of Scope

- Booked Time Entries, i.e. extending the running Time Entry into the future (`.scratch/ideas/issues/01-booked-time-entries.md`).
- Drag & drop editing in the Timeline (`.scratch/ideas/issues/02-timeline-drag-and-drop.md`).
- macOS Calendar integration (`.scratch/ideas/issues/03-calendar-integration.md`).
- CSV export (`.scratch/ideas/issues/04-csv-export.md`).
- Sync, iCloud, multiple devices; a separate backup feature.
- App Store distribution, sandboxing, notarization.
- Splitting Away Time inside the Away Time dialog (use Time Entry editing afterwards).
- Planned or future Time Entries.
- Automated UI tests.
- Support for macOS older than 27 or Intel Macs.

## Further Notes

- Decisions and terminology: `GLOSSARY.md`, `docs/adr/0001`–`0003`.
- Verified 2026-12-20 on the user's Mac: Xcode 27.3 toolchain compiles SwiftData `@Model`, and `SystemLanguageModel.default.availability` reports `available`.
- When a requirement turns out to inflate complexity disproportionately during implementation, raise it with the user with simpler alternatives before building it.
