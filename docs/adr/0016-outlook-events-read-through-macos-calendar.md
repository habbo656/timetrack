# Outlook events are read through macOS Calendar

The Timeline's second layer shows the events of the user's Outlook calendar (#3). The app reads them with EventKit from the Microsoft Exchange accounts that the user has set up in *System Settings › Internet Accounts*. macOS signs in and fetches the events; the app needs no account, no network access and no registration with Microsoft. All data stays on this Mac (`docs/adr/0001-local-only-storage-with-swiftdata.md`), and the calendar is only read, never changed.

- **Only Exchange accounts count**, and not the calendars of colleagues in them who gave the user access. Private calendars, birthdays and holidays would only be in the way. macOS offers no access to single accounts, so the app asks for all calendars and picks these.
- **The calendar sits behind `CalendarProvider`** in the core, with fake ones for tests and isolated runs.

Rejected:

- **Microsoft Graph**, the first plan for #3. It needs an app registration in Microsoft Entra, which the maintainer cannot create, and most likely an administrator's approval. It was built and replaced before a release: commit 7fc75f8, unless the branch was squashed.
- **The ICS link of a published calendar.** The maintainer's organization allows publishing only free/busy, without titles, and updates can take hours.

## What is stored

- The store holds the last known events (id, title, times, series), so that they stay visible when the access or the account is gone. Disconnecting deletes them; the permission itself can be withdrawn only in System Settings.
- What was taken over or hidden is stored apart from the events (`StoredCalendarDecision`), since each refresh replaces those. It holds the ids of the event and its series and the chosen Project, no title. It outlasts disconnecting, or connecting again would offer everything once more.
- The ids are those of the server (`calendarItemExternalIdentifier`), since the local ones can change when macOS syncs anew. All occurrences of a recurring event share one, so theirs is completed with the originally planned time.

## Consequences

- **It may stop working by 1 April 2027.** As of December 2026, macOS reads Microsoft 365 calendars through EWS, which Microsoft is switching off until then. Apple has announced a replacement, without a date. The app cannot tell that macOS no longer gets new events: it goes on showing the last ones. When Apple's update is there, nothing has to change here.
- The app needs the entitlement `com.apple.security.personal-information.calendars` (`docs/adr/0013-sandboxed-app-without-the-app-store.md`) and the user's permission. macOS ties that to the app's signature, and an ad-hoc signature changes with every build. So it may have to ask again after each update; the app then says so and offers a button, instead of letting macOS ask out of nowhere.
- How current the events are is up to macOS (*Calendar › Settings › Accounts › Refresh Calendars*).
