# The debug options stay in release builds

The launch options (`LaunchOptions`), the snapshots (`DebugSnapshot`), the simulated language model (`SimulatedGenerator`) and the demo data (`TimetrackMockData`) are part of every build, also of the released app (#109). They are documented for testing in `docs/agents/snapshots.md`.

Compiling them only into Debug builds was rejected: then the app a user installs could not be tested with them, only another build of it, while a release is built and checked by hand on `docs/manual-test-plan.md`. With them, the installed app shows any window on demo data, also states that are hard to reach otherwise, without touching the user's data.

## Consequences

- The options are read from the command line only. Without them, the app creates no demo data; the widget gallery uses the demo Projects for its examples.
- An option that writes, simulates or replaces something must have an effect only in isolated runs (docs/adr/0006). Two older ones do not check that: `--submit` and `--report-editor overlap` can change the user's store in a plain run, as the documentation says.
