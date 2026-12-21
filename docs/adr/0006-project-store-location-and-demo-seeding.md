# Project store location, demo seeding and isolated runs

The app keeps its SwiftData store at `~/Library/Application Support/Timetrack/Timetrack.store`, the standard location Time Machine backs up (spec #5, story 89). `TimetrackCore`'s `ProjectBook` takes either that file URL or an in-memory configuration, so core tests and the app share one public API.

If the store cannot be opened (a failed migration, a damaged file), the app names the error in an alert and quits. Falling back to an in-memory store was rejected: the user would keep working on demo Projects and lose every change at quit without notice.

While the mock history of the Phase 1 prototype is still in use (until #21; since #16 tracking is real and only mirrored into it), an empty store is seeded on launch with the four demo Projects (Acme, Internal, Website, Legacy) under fixed ids (`MockData.demoProjects`), so mock Activities and Time Entries still line up with real, persistent Projects. Deleting a Project is refused while real or mock Time Entries use it. Once the mock history is gone, the demo Projects are ordinary Projects the user can delete. Leaving the store unseeded was rejected because the Report would show all mock history under "No Project" in the meantime.

Snapshot, `--describe-menubar` and `--now` runs open an in-memory store seeded the same way plus the mock history's Activities and Time Entries (the running one unless `--tracking off`), so the menu bar and the Input Line suggestions show them, with the clock pinned by `--now`, so their output is reproducible and the user's store is never read or written.

## Consequences

#21 must drop the seeding together with the mock history, or the demo Projects reappear whenever the user empties the store.
