# Versioned store schema, copied before a migration

The user's whole history is in one SwiftData store, so an update must never leave it unreadable. The schema is a `VersionedSchema` with a `SchemaMigrationPlan` from v1 on. `StoreSchemaV0` describes what v0.2.0 wrote, `StoreSchemaV1` what v0.3.0 and v1.0.0 wrote; `StoreSchemaV2` adds the setting for tracking meetings (#46), the booking of the running Time Entry (#58), Planned Entries (#1) and Calendar Events (#3). The models of past versions are frozen copies; the current version lists the models the app uses.

Relying on SwiftData's automatic migration alone was rejected: it covers only simple differences, and a later change that needs more could not tell which version it starts from.

Before a store whose models differ is opened, it is copied with SQLite's `-wal` and `-shm` files to `Backups/Before update <date and time>/` beside it. Without a copy (e.g. a full disk) nothing is migrated: the app reports the error and quits (ADR 0006). Copies are never deleted by the app; migrations are rare and the store is small.

A store of no released version, written by a build between two releases, is copied as well and then left to SwiftData's automatic migration.

Stores written by the released versions' own code are test fixtures (`TimetrackCoreTests/Stores`); the tests open each and check its content.

## Consequences

Changing a model takes more steps than before (`docs/agents/architecture.md`). An older app version cannot open a migrated store; going back means putting the copy back.
