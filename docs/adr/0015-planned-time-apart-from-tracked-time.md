# Planned time is stored apart from tracked time

The Timeline shows planned time as a second layer (#1), and Calendar Events (#3, `docs/adr/0016-calendar-events-read-through-macos-calendar.md`). A Planned Entry is a model of its own, `StoredPlannedEntry`, with its own description and Project id. Tracking only ever writes time up to now, so a running Time Entry and a plan never collide.

A flag on `TimeEntry` was rejected. Time Entries never overlap and never lie in the future, and every query relies on that: Report, Overtime Balance, Project Summaries, export, Fill Gaps, suggestions and widgets would each have to leave planned ones out, and forgetting one would count time nobody worked. A Planned Entry also has no Activity, since an Activity exists only as long as it has Time Entries and is suggested in the Input Line.

## Taking over changes tracked time

A plan becomes tracked time only when the user takes it over, never by itself. Then it wins: overlapped Time Entries are shortened, split or removed. Someone in a meeting away from the Mac typically left the previous Activity running, so the tracked time is what is wrong; refusing the overlap, as for edits by hand, would make the user correct each Time Entry first. Because this removes tracked time, a preview shows every change, and ⌘Z takes all of it back in one step.

An ongoing plan becomes the running Activity, booked until its planned end (#58), rather than a Time Entry that ends in the future.

## Consequences

Whatever is to use planned time has to ask for it (`plannedEntries(from:to:)`). `EditUndo` covers Planned Entries and the booking besides Time Entries, Activities and Days Off. A Project can be deleted while Planned Entries use it; they stay with No Project.
