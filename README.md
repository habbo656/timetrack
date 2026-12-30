# Timetrack

**A menu bar time tracker for your Mac: type what you are working on, and get a report per project and day, including a summary of what you did.**

![The Report's Week view: a calendar with tracked time on the left, totals and projects per day on the right](docs/images/report-week.png)

## Who it is for

Timetrack is for people who work on several projects a day and have to account for their time: freelancers, consultants, developers and employees who fill in a timesheet. It is made for one person on one Mac.

It has no team features, no invoicing and no sync between devices. If you need those, another tool will serve you better.

## Features

- **Start in seconds.** Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd> in any app, type an activity such as `Fix login @Acme` and press Return. Earlier activities and your projects are suggested as you type; `stop` ends tracking.

  ![The Input Line with project suggestions after typing @](docs/images/input-line.png)

- **Notices when you are away.** Tracking stops when you are inactive, lock the screen or let the Mac sleep. When you return, you decide what the time was: work or a break. And when you work without anything running, it reminds you.
- **Tracks your Teams meetings.** If you turn it on, Timetrack notices when you are in a Microsoft Teams call and tracks it by itself. Afterwards it asks what the meeting was about, and your previous activity continues.
- **Widgets for your desktop.** *Now* shows the running activity and its duration, *Today* your tracked time against your target hours and, in the medium size, the time per project. To add them, right-click the desktop and choose **Edit Widgets**.
- **Report by day, week and month.** A calendar shows your day at a glance, next to it the time per project, rounded to the step you choose (15 minutes by default). Plan ahead in the same calendar and take a planned entry over once it has started; until then it does not count as tracked time. The events of your Apple Calendar, including Outlook, Google and other accounts set up there, can appear as well.
- **Easy to correct.** Change, add, split or delete entries in the report, and close short gaps between them in one go.
- **Summaries written on your Mac.** Apple's on-device language model turns your activities into bullet points per project and day. You can edit them and adjust the prompt, use a model of your own in [Ollama](https://ollama.com) instead, or turn the language model off and have your activities listed.
- **Copy as Markdown.** Paste the report into a timesheet, wiki or email, in a format you define with a template.
- **Target hours and overtime.** Set your hours per week and from when they apply, enter vacation and holidays, and see your overtime balance.

The app is available in English and German.

## Installation

**You need** a Mac with Apple Silicon (M1 or later) and macOS 27 or later. The written summaries also need Apple Intelligence to be turned on, or [Ollama](https://ollama.com) with a model of your choice (*Settings › Report*); without either, Timetrack lists your activities instead.

1. Download `Timetrack-X.Y.Z.dmg` from the newest entry on the [Releases page](https://github.com/habbo656/timetrack/releases).
2. Open the file and drag **Timetrack** onto the **Applications** folder.
3. Open Timetrack from Applications. macOS blocks it the first time; allow it as described below.
4. A short introduction opens and helps you create your first projects and start your first activity. If you like, connect your calendar there and let Timetrack track your Teams meetings. On its last page, you choose whether Timetrack starts when you log in. You can skip the introduction and show it again under *Settings › General*. After that, you find Timetrack in the menu bar at the top right; it has no Dock icon while its windows are closed.

### Installing with Homebrew

If you use [Homebrew](https://brew.sh), this replaces steps 1 and 2:

```sh
brew install --cask habbo656/tap/timetrack
```

macOS blocks the app in the same way, after the installation and after every upgrade; allow it as described below. Homebrew does not do that for you, because it would bypass a protection of macOS.

### Allowing the app in macOS

At the first start, macOS says that it cannot check Timetrack for malicious software. The reason: Timetrack is not *notarized*. Notarization is an automatic malware scan by Apple, and it requires a paid Apple developer membership, which this free project does not have. The message does not mean that something harmful was found, but it does mean that Apple has not checked the app. Only continue if you downloaded it from the Releases page above and trust this project; the source code is here for you to inspect.

1. In the warning, click **Done** (not *Move to Trash*).
2. Open **System Settings › Privacy & Security** and scroll down to **Security**.
3. Next to the message about Timetrack, click **Open Anyway**. The button is only there for about an hour after you tried to open the app.
4. Confirm, and enter your password if macOS asks for it.

macOS remembers this for the installed version. After an update, you have to allow the new version once more. Apple describes the procedure in the [Mac User Guide](https://support.apple.com/guide/mac-help/mh40616/mac).

### Updating

Timetrack does not look for new versions itself. To hear about them, open the [project page](https://github.com/habbo656/timetrack) while signed in to GitHub and choose **Watch › Custom › Releases**; GitHub then notifies you. Without an account, subscribe to the [release feed](https://github.com/habbo656/timetrack/releases.atom) in a feed reader. *Settings › General* shows the version you have.

To update, quit Timetrack from its menu, then install the new version over the old one. Your data stays.

With Homebrew, run `brew update` and `brew upgrade --cask timetrack` instead. It quits Timetrack and tries to open the new version, which macOS blocks until you allow it. If you are asked whether to save changes in Timetrack, answer that first; the terminal may also ask for permission to control Timetrack, so that it can quit it.

**From version 0.3.0 or earlier**, the new version starts without your projects and times, because it stores its data in another place. Keyboard shortcuts are kept. To keep your data, open the new version once and quit it. Then copy the content of `~/Library/Application Support/Timetrack` as described under **Restore** below.

### Backing up and moving to a new Mac

Your data is stored only on your Mac, in the folder `~/Library/Containers/de.habbo656.timetrack/Data/Library/Application Support/Timetrack`: projects, tracked time, summaries and settings. Time Machine includes it if you use it. To open the folder, choose **Go › Go to Folder…** in the Finder and paste the path.

- **Back up by hand:** quit Timetrack from its menu, then copy the whole `Timetrack` folder to another disk. Always copy the complete folder: the file `Timetrack.store` alone may lack most of your data.
- **Restore:** quit Timetrack and move the present `Timetrack` folder, if there is one, somewhere else. Put a copy of your backup in its place and open Timetrack. Do not merge the two folders. Use the version of Timetrack that made the backup or a newer one; an older version may not be able to read it.
- **Move to a new Mac:** back up on the old Mac, install Timetrack on the new one, open it once and quit it, so that macOS creates the folders, and restore the folder there. From then on, track on one Mac only, since the two do not sync. Keyboard shortcuts you changed are not in the folder; set them again under *Settings › General*.

### Uninstalling

1. In Timetrack, turn off **Launch at login**, if it is on, under *Settings › General*, so that no login item stays behind.
2. Quit Timetrack from its menu and move it from Applications to the Trash.
3. Delete what it stored, if you no longer need it. **The first folder holds all your tracked time**; without a backup, it is gone for good.

| Location | What it is |
|---|---|
| `~/Library/Containers/de.habbo656.timetrack` | All your data and settings, copies made before an update changed the data format (`Backups`), keyboard shortcuts you changed, and window positions. The Finder may show the folder as "Timetrack" |
| `~/Library/Application Scripts/de.habbo656.timetrack` | An empty folder made by macOS |
| `~/Library/Application Support/Timetrack Widgets` | What the widgets show |
| `~/Library/Containers/de.habbo656.timetrack.widgets` | Only if you used the widgets: their last content |
| `~/Library/Application Scripts/de.habbo656.timetrack.widgets` | Only if you used the widgets: an empty folder made by macOS |

With Homebrew, `brew uninstall --cask timetrack` replaces step 2. With `--zap`, it also moves all these locations, including your tracked time, to the Trash. If it says that a folder in `Containers` could not be trashed, macOS protected it: your data in it is gone, and you can delete the empty rest in the Finder.

Versions up to 0.3.0 stored their data in `~/Library/Application Support/Timetrack`. Newer versions do not touch that folder.

macOS itself may also keep crash reports, temporary files and your notification setting for Timetrack.

## Permissions

Timetrack needs very little access. All four items are optional, and you can change them at any time.

| Permission | What it is for | Without it |
|---|---|---|
| **Notifications** (macOS asks when you allow them in the introduction, or when the first reminder is due) | Reminds you when you have been working for a while and nothing is being tracked. Timetrack sends no other notifications. | No reminders; everything else works. |
| **Calendars** (only when you connect your calendar, in the introduction or under *Settings › Calendar*) | Shows the events of the calendars you choose in the Report, so that you can take them over as tracked time. macOS can only allow access to all calendars; Timetrack uses just the chosen ones and never changes them. | No calendar events; everything else works. |
| **Local network** (macOS may ask, only if you use Ollama on another computer in your network) | Reaches the computer whose address you entered, to write summaries. | No summaries by that computer; your activities are listed instead. |
| **Login item** (only if you turn it on, in the introduction or later; macOS may tell you about it) | Starts Timetrack when you log in, so that it is ready and no working time is missed. Turn it on or off in Timetrack under *Settings › General*, or in *System Settings › General › Login Items*. | You start Timetrack yourself. |

**What it does not ask for:** Accessibility, Input Monitoring, screen recording, contacts, camera, microphone or location. To notice that you are away, Timetrack only asks macOS *how long ago* the last keyboard or mouse input was, and whether the screen is locked or the Mac asleep. It does not see what you type or which apps you use. The one exception is off until you turn it on, in the introduction or under *Settings › Time Tracking › Track Microsoft Teams meetings*: then Timetrack asks macOS every few seconds *whether* Teams is using the microphone. It cannot hear anything, and does not learn who you talk to or what the meeting is called.

Timetrack also runs in the *App Sandbox* of macOS: it cannot open your documents or other apps' data. It uses the network for one thing only: if you select Ollama for the summaries, it connects to the address you entered, and to nothing else. Unless you do, it makes no connections.

## Privacy

Everything you enter stays on your Mac, with one exception that you have to choose yourself. There is no account, no cloud and no analytics, and the summaries are written by Apple's language model on your device.

The exception is Ollama. If you select it under *Settings › Report*, Timetrack sends the activities to summarize, with their durations and your prompt, to the address you entered. By default that is your own Mac, so they stay there. They leave it if you enter the address of another computer or select one of Ollama's cloud models, which run on Ollama's servers; Timetrack warns you in both cases.

## Building from source

You need Xcode with the macOS 27 SDK and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/Timetrack.app
```

More for developers: [AGENTS.md](AGENTS.md). Found a bug or missing something? [Open an issue](https://github.com/habbo656/timetrack/issues).

## Support

Timetrack is free. If it helps you and you would like to support its development, you can [buy me a coffee](https://buymeacoffee.com/habbo656).

## License

Timetrack is source-available under the [PolyForm Internal Use License 1.0.0](LICENSE), with an additional permission for personal use. In short (the license text is what counts):

- **Allowed:** using the app for free, privately and at work, reading the source code, and changing it for your own or your company's internal use.
- **Not allowed:** passing on or selling the app or its source code, changed or not. To share Timetrack, link to this page.

Timetrack uses [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus, under the MIT license.
