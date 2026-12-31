# The widgets read a file written by the app

The widgets (#82) run in an extension that macOS loads only sandboxed, in a process of its own. The app writes what they show into `~/Library/Application Support/Timetrack Widgets/widgets.json`, and the extension reads that folder through the entitlement `com.apple.security.temporary-exception.files.home-relative-path.read-only`.

- **Not an App Group**, the usual way: macOS protects its container by the Team ID, which an ad-hoc signed app (docs/adr/0002) does not have. The app, sandboxed too since docs/adr/0013, writes there through the read-write variant of that exception. The file was tested with ad-hoc signed builds, including an update with a new signature, without an access prompt.
- **Not the store**: the extension would open the SwiftData store beside the running app and need write access or its migrations. The store lies in the app's container, out of the extension's reach.

The file holds the Day's finished times, the running Time Entry and the next Days' Target Hours rather than finished texts. It therefore changes only with the user's data or the Day, and the widgets count on from it by themselves: macOS limits how often widgets are reloaded. That calculation is in `TimetrackCore` (`WidgetSnapshot.swift`) and must agree with the Report's.

Only the user may read the file and its folder (`0600` and `0700`). The widgets show nothing from a file that the app cannot have written: larger than one megabyte, or with impossible values. That keeps other users out, but not other programs of the same user.

## Planning one hour ahead while tracking

While tracking, the widgets plan one entry per minute for 60 minutes, then macOS asks them for a new timeline (`.atEnd`). These reloads count against the daily budget (#175): the log of `chronod` on macOS 27 lists them as `timelineExhausted-…-budgeted`. Most of the reloads the app asks for are budgeted too.

It stays at 60 minutes:

- Apple states a budget of typically 40 to 70 reloads a day for a widget viewed often, and a separate one for each widget.
- Every reload starts the hour anew, so a tracking day of ten hours costs at most about ten of these reloads per widget.
- A longer plan would let the widgets count on for longer after a crash.

An exhausted budget was not observed, but no full day of uninterrupted tracking was measured. If widgets become stale on such days, plan further ahead (`WidgetSnapshot.plannedMinutes`). To check:

```sh
log show --last 24h --predicate 'process == "chronod" AND eventMessage CONTAINS "timetrack.widgets" AND eventMessage CONTAINS "record reload"'
```

## Consequences

The app rewrites the file every minute as a sign of life. After a crash the widgets go on counting for up to an hour, until macOS asks them for new content and they find the file older than five minutes; tracking then counts as stopped when it was last written.

The temporary exception is not allowed in the App Store, which docs/adr/0002 rules out anyway.
