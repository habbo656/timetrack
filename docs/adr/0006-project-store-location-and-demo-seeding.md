# Project store location, demo seeding and isolated runs

The app keeps its SwiftData store at `Library/Application Support/Timetrack/Timetrack.store` in its container (docs/adr/0013; until v0.3.0 in the user's own Library), a location Time Machine backs up (spec #5, story 89). `TimetrackCore`'s `ProjectBook` takes either that file URL or an in-memory configuration, so core tests and the app share one public API.

If the store cannot be opened (a failed migration, a damaged file), the app names the error in an alert and quits; after a failed migration also the copy made before it (docs/adr/0011). Falling back to an in-memory store was rejected: the user would keep working on demo Projects and lose every change at quit without notice.

The persistent store starts empty. Until #25 an empty one was seeded with four demo Projects (Acme, Internal, Website, Legacy) for the Phase 1 prototype's mock data; in stores from that time they are ordinary Projects, which the user can delete as long as no Time Entries use them.

Runs with `--snapshot`, `--describe-menubar`, `--introduction` or `--now` open an in-memory store seeded with the demo Projects under fixed ids (`DemoData.demoProjects`), the demo Days Off, the demo Project Summaries and the demo history's Activities and Time Entries (the running one unless `--tracking off`), so the menu bar and the Input Line suggestions show them, with the clock pinned by `--now`, so their output is reproducible and the user's store is never read or written. With `--introduction` the store is empty instead, as for a new user, unless `--tracking` is given. The app layer's tests are such a run at compile time (`APP_TESTS`) and have no host app: a hosted test would launch Timetrack itself, next to the one the user may be running, with its settings.

## Consequences

A new user has no Projects until they create one, in the introduction that opens at the first start (#81) or in the Projects window.
