# Teams calls are noticed by Teams using the microphone

Timetrack tracks Microsoft Teams meetings by itself (#46). It polls Core Audio for whether a process of Teams uses the microphone (`kAudioProcessPropertyIsRunningInput`), and asks the user for the title afterwards.

Tried in real calls on macOS 27.3 (#57): the state is readable in App Sandbox (docs/adr/0013) without any permission, stays on while muted and with the screen locked, and goes off within seconds of leaving. It is polled because its listeners are reported not to fire.

- **Not the window titles**, although they may name the meeting: they need the Accessibility API, which App Sandbox blocks, also with an exception for `com.apple.axserver`.
- **Not Teams' local API**: Microsoft retired it on 30 June 2026.

## Consequences

- The preview before joining uses the microphone, too, and counts as part of the meeting; calls under 30 seconds are ignored.
- Meetings back to back are separate only when Teams releases the microphone between them for longer than a poll (5 seconds).
- Teams in the browser is not noticed: the microphone then belongs to the browser.
- The setting is off by default, since the app otherwise does not look at other apps.
