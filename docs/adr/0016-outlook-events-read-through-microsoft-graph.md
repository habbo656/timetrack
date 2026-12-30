# Outlook events are read through Microsoft Graph

The Timeline's second layer shows the events of the user's Microsoft 365 calendar (#3). The app reads them itself through Microsoft Graph, after the user has signed in on Microsoft's own page. All data stays on this Mac (`docs/adr/0001-local-only-storage-with-swiftdata.md`): events only come in, nothing the user tracks goes out, and the calendar is only read, never changed.

- **Least permission:** the delegated `Calendars.ReadBasic`, Microsoft's least privilege for `GET /me/calendarView`. It leaves out bodies and attachments. The app asks only for the fields it needs, and besides that only for `offline_access`, which keeps the sign-in; not for the profile, so Settings cannot name the account.
- **Sign-in:** OAuth 2.0 authorization code flow with PKCE as a public client, without a secret, in `ASWebAuthenticationSession`. Microsoft's library MSAL was not used: one more dependency for two requests, and its shared keychain group needs a Team ID (`docs/adr/0002-personal-distribution-without-app-store.md`).
- **Providers sit behind `CalendarProvider`** in the core. Google or Apple's Calendar can become further ones; for tests and isolated runs there are fake ones.

Rejected: macOS Calendar through EventKit, which for Microsoft 365 depends on EWS, and Microsoft is switching that off; and Outlook's published ICS link, which is hours late and lets anyone with the link read the calendar. The link stays the fallback if an organization refuses the sign-in.

## What is stored

- The refresh token lies in the login keychain, the access token only in memory.
- The store holds the last known events (id, title, times, series), so that they stay visible offline. Disconnecting deletes them and the token; signing in again keeps them until new ones are read.
- What was taken over or hidden is stored apart from the events (`StoredCalendarDecision`), since each refresh replaces those. It holds the ids of the event and its series and the chosen Project, no title. It outlasts disconnecting, or connecting again would offer everything once more.

## Consequences

- The app needs the entitlement `com.apple.security.network.client` (`docs/adr/0013-sandboxed-app-without-the-app-store.md`). It uses the network only while a calendar is connected.
- The keychain ties its item to the app's signature. An ad-hoc signature changes with every build, so macOS may ask for access after an update; after "Deny", the app asks the user to sign in again.
- Many organizations let only an administrator approve such an app. The app recognizes this by Microsoft's error numbers, which are documented as subject to change; without them, it falls back to the general codes of OAuth. When the user just closes Microsoft's page, the app cannot know why, so its message mentions the approval, too.
- The registration with Microsoft belongs to the maintainer. Its client ID is no secret and is entered in `MicrosoftCalendar.registeredClientID`; while that is empty, the app offers no calendar.
