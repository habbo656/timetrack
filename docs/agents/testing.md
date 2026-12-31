# Testing

The commands for the core's and the app layer's tests are in `AGENTS.md`. Pictures of single windows: `docs/agents/snapshots.md`. What only a person can check is in `docs/manual-test-plan.md`: add a step there when a change needs one.

## Swift Testing

Inside `#expect`, write predicates as closures (`contains { $0.isEdited }`), not key paths (`contains(where: \.isEdited)`): the macro expansion fails to compile with a spurious "call can throw" error. Nor call an unwrapped closure directly (`try #require(action)()`): that crashes the compiler; assign it first.

## Store files

A core test that needs a store file removes it with `defer { removeStore(at: url) }`, which also removes SQLite's files beside it, or removes the folder it lies in.

## App layer

The tests (`AppTests/`) run without the app: their target compiles the sources in `App/` itself, except `TimetrackApp.swift` and `AppDelegate.swift`, with the condition `APP_TESTS`, which makes every run an isolated one at a pinned time (`LaunchOptions.arguments`).

- `TestApp` is the fixture: an `AppStore` on an in-memory store with a small history. `whileSavingFails` simulates failed saves.
- Test the models, not views or windows; CI checks windows by rendering them. Exceptions, all without showing a window: `AwayTimeKeyboardTests` hosts the Away Time dialog to send it keys, `HostedWindowTests` closes the Projects window, `SettingTextTests` types into the Summary Prompt's editor and leaves it.
- Texts are the English source, since the String Catalog is not part of the target; dates follow the Mac's locale and time zone.

## Windows and translations, as CI checks them

Both need a Debug build first. CI builds the Release configuration only on `main`.

- `.github/ci/render-windows.sh [<folder>]` renders the main windows in English and German into `build/windows` and fails if one is missing or blank; add new main windows to its `all_windows`. It needs `timeout` (part of macOS 27, else `brew install coreutils`). It takes about 20 seconds and opens windows, so keep your hands off the keyboard. In CI it needs a login session, a failure blocks the pull request, and the pictures are the run's artifact `windows`.
- `.github/ci/check-translations.py` fails for keys without a German translation in `App/Localizable.xcstrings` and `App/InfoPlist.xcstrings`, for texts in the code that the first lacks, and for usage descriptions in `project.yml` that the second lacks.

## Mouse handling

Check it by posting `NSEvent`s to the Report window from temporary code in `AppDelegate.takeSnapshot`.

- The window must be active: in an inactive one, drags on empty space do not start, while buttons and drags on blocks work.
- Scroll events come from `CGEvent(scrollWheelEvent2Source:…)` with field 51 set to the window number, posted with `NSApp.postEvent`. They carry no usable `locationInWindow`, so replace its getter in the temporary code.
- `DebugSnapshot.capture` quits the app after one picture.

## Accessibility

Check it without VoiceOver from temporary code in `AppDelegate.takeSnapshot`: `AXUIElementCreateApplication(getpid())` reads the app's own accessibility tree and performs its actions, without any permission (the in-process `NSAccessibility` children of SwiftUI views stay empty).

The Tab key and the Space bar work only in the key window of the active app: call `NSApp.activate(ignoringOtherApps: true)` in the temporary code before posting key events. "Keyboard navigation" from System Settings cannot be set with a launch option. To simulate it for one process, insert a library (`DYLD_INSERT_LIBRARIES`) that interposes `CFPreferencesCopyValue` and returns 2 for `AppleKeyboardUIMode`; it works if `NSApp.isFullKeyboardAccessEnabled` is true.
