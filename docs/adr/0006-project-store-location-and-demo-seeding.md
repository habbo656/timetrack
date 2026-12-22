# Project store location, demo seeding and isolated runs

The app keeps its SwiftData store at `~/Library/Application Support/Timetrack/Timetrack.store`, the standard location Time Machine backs up (spec #5, story 89). `TimetrackCore`'s `ProjectBook` takes either that file URL or an in-memory configuration, so core tests and the app share one public API.

If the store cannot be opened (a failed migration, a damaged file), the app names the error in an alert and quits. Falling back to an in-memory store was rejected: the user would keep working on demo Projects and lose every change at quit without notice.

An empty store is seeded on launch with the four demo Projects (Acme, Internal, Website, Legacy) under fixed ids (`MockData.demoProjects`). The seeding was introduced for the Phase 1 prototype's mock history, which the Report would otherwise have shown under "No Project". Since #24 the app keeps no mock copy of the history any more; what still refers to the demo Projects by id is the mock Project Summaries (until #25) and, in isolated runs, the mock history. The demo Projects are ordinary Projects: the user can delete one as long as no Time Entries use it.

Snapshot, `--describe-menubar` and `--now` runs open an in-memory store seeded the same way plus the mock Days Off and the mock history's Activities and Time Entries (the running one unless `--tracking off`), so the menu bar and the Input Line suggestions show them, with the clock pinned by `--now`, so their output is reproducible and the user's store is never read or written.

## Consequences

The demo Projects reappear at the next launch whenever the user deletes all Projects. #25 must therefore drop the seeding of the persistent store together with the mock Project Summaries; the isolated store keeps it for its mock history.
