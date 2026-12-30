# Local-only storage with SwiftData

All data (Projects, Activities, Time Entries, settings) lives only on this Mac, persisted with SwiftData; there is no iCloud or other sync. SwiftData is Apple's default and needs no third-party dependency; SQLite via GRDB was considered for its finer query control in reports but rejected for the extra dependency. Adding sync later means migrating the store.

Since #161 there is one exception to data staying on this Mac: Activities are sent to Ollama for Project Summaries if the user selects it, which may run elsewhere (docs/adr/0017).

## Consequences

SwiftData's `@Model` macro plugin ships only with Xcode, not with the Command Line Tools, so building the app requires a full Xcode installation (verified 2026-12-20 with Swift 6.3.3 CLT).
