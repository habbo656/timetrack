# Manual test plan

What a person checks before a release, because it depends on macOS, a real mouse or a second account. The core and app tests, the rendered windows and the translation check run in CI (`docs/agents/testing.md`) and are not repeated here.

**How to use it**

- Work through the parts in order. Part 0 prepares everything once; the last parts delete data.
- Tick the boxes in a copy, not in this file: `gh issue create --title "Manual test run for vX.Y.Z" --body-file docs/manual-test-plan.md`.
- Something else happens than expected: file an issue with the step's number, and add its link to the step. An unclear result is a failure, too.
- Skipped a step, e.g. for lack of hardware: write that behind it instead of ticking it.
- For a small release, run the parts its changes touch, and always parts 1, 3, 12 and 13.
- To look at a window in a state that is hard to reach, start the installed app with [launch options](agents/snapshots.md#testing-with-the-installed-app). They show demo data and leave yours alone. They do not replace a step.
- The steps use the English words. The German ones are in the [table at the end](#german-words).

## 0. Prepare once

In **your own account**:

- [ ] **0.1** In Timetrack, turn off *Settings › General › Launch at login*, then choose *Quit Timetrack*. Do not open it in this account again before the release is decided: the version under test would open your real data.
- [ ] **0.2** Copy the folder `~/Library/Containers/de.habbo656.timetrack/Data/Library/Application Support/Timetrack` to another disk (up to v0.3.0: `~/Library/Application Support/Timetrack`).
- [ ] **0.3** Compress `/Applications/Timetrack.app` in the Finder, keep the ZIP file and delete the app. The version under test takes its place, and widgets and links must not reach another copy.
- [ ] **0.4** In the repository, on the commit to release, build the DMG with the planned version, then offer it for download until step 0.6 is done. Downloading it makes macOS treat it like one from GitHub.

  ```sh
  .github/release/build-dmg.sh X.Y.Z
  python3 -m http.server 8000 --bind 127.0.0.1 --directory build/release
  ```

- [ ] **0.5** In *System Settings › Users & Groups*, create a standard account "Timetrack Test". Create a second one, "Timetrack Move", unless you have another Mac with Apple Silicon and macOS 27 for part 13. Have an administrator's name and password ready: macOS asks for them when a standard account installs an app.

In the account **Timetrack Test**, where everything from here on happens:

- [ ] **0.6** In Safari, download `http://localhost:8000/Timetrack-X.Y.Z.dmg` and, from the [Releases page](https://github.com/habbo656/timetrack/releases), the DMG of the previous release (for v1 also v0.2.0).
- [ ] **0.7** *System Settings › Lock Screen*: let the display and the screen saver start after 10 minutes or later, and require the password immediately.
- [ ] **0.8** *System Settings › Keyboard › Input Sources › Edit…*: set up two input sources, e.g. German and U.S. Under *Keyboard Shortcuts… › Input Sources*, turn **off** "Select next source in Input menu" (⌃⌥Space) for now.
- [ ] **0.9** Have at hand: a trackpad, a mouse with a wheel, and an app in full screen, e.g. Safari.

## 1. Install and introduction

- [ ] **1.1** Open the DMG of the new version, drag Timetrack onto Applications and open it from there.
  - Expected: macOS blocks it. After *System Settings › Privacy & Security › Open Anyway* it starts, as `README.md` describes.
- [ ] **1.2** Look at the screen.
  - Expected: the introduction opens by itself, and the menu bar shows Timetrack's icon.
- [ ] **1.3** Click through the introduction: create the Projects `Acme` and `Beta`, start `Prepare meeting @Acme` with ⌃⌥Space, leave both questions about meetings as they are, and on the last page click "Allow Notifications" and allow them. Before you turn on "Launch at login?" there, look at *System Settings › General › Login Items & Extensions*.
  - Expected: "It is running!" appears after the start, "Allowed" after the permission. The menu bar icon changes. Timetrack is listed under the login items only once you turned it on.
- [ ] **1.4** Type `stop` in the Input Line, quit Timetrack from its menu and open it again.
  - Expected: no warning by macOS and no introduction.
- [ ] **1.5** Open *Settings › General*.
  - Expected: "Version" shows X.Y.Z and the number of commits. "Launch at login" is on, and Timetrack is listed in *System Settings › General › Login Items & Extensions*.
- [ ] **1.6** Set for the next parts: "Menu Bar Shows" to "Running Duration"; under "Time Tracking", inactivity to 2 min, "Assign Away Time without asking if shorter than" to 2 min, and "Remind me when nothing is tracked" off.

## 2. Input Line and its shortcut

- [ ] **2.1** Put Safari in full screen and press ⌃⌥Space. Press Esc, open it again and click into the web page.
  - Expected: the Input Line opens over Safari without leaving full screen, and takes what you type at once. Esc and the click close it.
- [ ] **2.2** In full screen, start `Short test`, and stop it with `stop` within the same minute.
  - Expected: a hint over Safari says that "Short test" was not recorded.
- [ ] **2.3** Open *Settings › General*. In System Settings, turn **on** the shortcut from step 0.8 and click into Timetrack's Settings window.
  - Expected: a notice below "Open Input Line" says that macOS also uses ⌃⌥Space to switch the input source. "Introduction › Show Again" shows the same on the page "Start your first Activity".
- [ ] **2.4** Press ⌃⌥Space a few times.
  - Expected: note what reacts: the Input Line, the input source or both. The notice must not contradict it.
- [ ] **2.5** Record another shortcut for "Open Input Line", e.g. ⌃⌥T, and press it.
  - Expected: the notice disappears at once, and the new shortcut opens the Input Line.
- [ ] **2.6** Record ⌃⌥Space again, so that the notice is back. Turn the macOS shortcut **off** and click into Timetrack's Settings window.
  - Expected: the notice disappears, and ⌃⌥Space opens the Input Line.

## 3. Away Time

Start `Desk work @Acme` before each step unless something is still running. "Lock" is ⌃⌘Q. Check the times in the Report afterwards.

- [ ] **3.1** Lock for about 20 seconds and unlock.
  - Expected: no question; the duration in the menu bar goes on, the absence included.
- [ ] **3.2** Put Safari in full screen, lock for 4 minutes and unlock. Choose "Last Activity:" and "Keep tracking", then "Apply".
  - Expected: "Welcome back" appears over Safari with the times of the lock and the unlock. After the answer, one Time Entry covers all of it and still runs.
- [ ] **3.3** Lock for 4 minutes and unlock. Leave the question open, lock again for a minute and unlock. Choose "Discard" and "Stop tracking".
  - Expected: there is still one dialog, and its Away Time now ends at the second unlock. The Time Entry ends at the first lock.
- [ ] **3.4** Lock for 4 minutes and unlock. With the question open, choose the Apple menu › *Sleep*, wake the Mac after a minute and unlock. Answer as you like.
  - Expected: one dialog, its Away Time ends at the last unlock.
- [ ] **3.5** Do not touch mouse and keyboard for 4 minutes, then move the mouse. Choose "New Activity:" with `Phone call @Beta`, and "Stop tracking".
  - Expected: within about 15 seconds the question appears; the Away Time starts at your last input. `Phone call` gets exactly that time.
- [ ] **3.6** Lock for 4 minutes and unlock. Do not touch anything for 4 minutes with the question open, then press Return and nothing else.
  - Expected: a beep; the dialog stays and shows the later end. (Without a beep if the dialog already showed the later end before you pressed Return.) The next Return applies the answer.
- [ ] **3.7** Choose the Apple menu › *Sleep* for 4 minutes, wake the Mac and unlock.
  - Expected: one question, from falling asleep to the unlock.
- [ ] **3.8** Just after the clock's minute changes, start `Right away @Beta` and lock within a few seconds. Unlock after 20 seconds.
  - Expected: no question and no hint; `Right away` still runs.
- [ ] **3.9** Stop. Start `Lost? @Beta` in the same way and lock within a few seconds, but unlock after 4 minutes. Choose "Discard" and "Stop tracking".
  - Expected: the question names `Lost?` as the last Activity. After the answer, a hint says that it was not recorded, and it is not in the Report.
- [ ] **3.10** After tracking for 3 minutes, run `killall -9 Timetrack` in Terminal. Open Timetrack 3 minutes later.
  - Expected: the question; the Away Time starts at most two minutes before the force quit.
- [ ] **3.11** While tracking, choose *Quit Timetrack*, and open it 3 minutes later.
  - Expected: the question, from quitting to opening.
- [ ] **3.12** While tracking, restart the Mac and log in to this account.
  - Expected: Timetrack starts by itself and asks about the time since the restart began.
- [ ] **3.13** Shortly before a full or half hour, choose "Book Until" in the menu and the first time. Lock at once, and unlock 4 minutes after that time. Look at the menu before you lock.
  - Expected: the menu and the tooltip say "booked until" with that time. After the unlock, the question appears, and the Away Time starts at the booked time, not at the lock.

## 4. No-timer Reminder

Under "Time Tracking", turn "Remind me when nothing is tracked" on; set "First reminder after" to 1 min and "Repeat every" to 5 min. In *System Settings › Notifications › Timetrack*, choose the alert style "Persistent". Nothing is being tracked. Locking and unlocking starts the wait for the first reminder anew.

- [ ] **4.1** Keep using the Mac for about two minutes. Click "Start" in the notification.
  - Expected: "Nothing is being tracked" appears, with sound, and "Start" opens the Input Line.
- [ ] **4.2** Close the Input Line and keep using the Mac.
  - Expected: the next reminder comes about 5 minutes after the first. There is only one in Notification Center.
- [ ] **4.3** Lock and unlock. Open the Input Line, type `Half a sent` and leave it open until the reminder comes. Click the notification itself.
  - Expected: the Input Line is open and still contains `Half a sent`.
- [ ] **4.4** Repeat 4.3, but click "Start" in the notification.
  - Expected: the same.
- [ ] **4.5** Turn off "Allow notifications" for Timetrack in System Settings. Lock, unlock and use the Mac for three minutes. Then open *Settings › General › Introduction › Show Again* and go to the last page.
  - Expected: no reminder, tracking works as before, and the page says "Notifications are off."
- [ ] **4.6** Allow notifications again. Turn the reminder off in Timetrack.

## 4a. Teams meetings

Needs the Microsoft Teams app and a second person or device to call. Turn on *Settings › Time Tracking › Track Microsoft Teams meetings*. Start `Desk work @Acme` first.

- [ ] **4a.1** Join a meeting, stay for 3 minutes, mute yourself for one of them, and leave.
  - Expected: about 30 seconds after the preview opened, the menu bar shows "Teams meeting", counted from the preview. After leaving, the Input Line asks what the meeting was about, and `Desk work` runs again. macOS asks for no permission.
- [ ] **4a.2** Click into another app, then type `Kickoff @Beta` behind "Meeting: " and press Return.
  - Expected: the question stays open on the click. The Report shows "Meeting: Kickoff" under Beta with the meeting's times.
- [ ] **4a.3** In another call, lock the screen for 3 minutes and unlock.
  - Expected: no question about Away Time; the meeting still runs.
- [ ] **4a.4** Join a meeting again and leave after 2 minutes. In the question, choose "Part of “Desk work”" with the arrow keys and Return.
  - Expected: in the Report, `Desk work` is one Time Entry across the meeting. ⌘Z brings the meeting back.
- [ ] **4a.5** Open the preview of a meeting and cancel it within 20 seconds.
  - Expected: nothing changes.

## 4b. Calendar events

Needs a Microsoft Exchange account whose events the Calendar app shows, and a private calendar with an event today. In Outlook, create for today one event that has passed, one that is ongoing, one in the future, a daily one, an all-day one and one that you decline. Wait until the Calendar app shows them.

- [ ] **4b.1** Choose *Settings › Calendar › Connect…*, and choose "Don't Allow" when macOS asks.
  - Expected: Settings says that Timetrack is not allowed to read the calendars. "Open System Settings…" opens *Privacy & Security › Calendars*.
- [ ] **4b.2** Allow full access there, return and connect again.
  - Expected: Settings shows "Connected" and lists all calendars with their accounts, except birthdays. Those of the Exchange account are turned on, the others and those of colleagues off.
- [ ] **4b.3** Open the Report's Week and Day.
  - Expected: the events have an outline and, where there is room, a calendar symbol; the all-day and the declined one and those of the private calendar are missing. They cannot be dragged. The Month shows none.
- [ ] **4b.4** Take over the one that has passed (double-click) and the daily one of today, both with a Project. Take over the daily one of another past Day.
  - Expected: the preview is that of a Planned Entry, with the title "Take Over Event". For the second daily one, the Project is preselected. One ⌘Z brings an event back.
- [ ] **4b.5** Hide an event with the Delete key. In Outlook, move another one and a single occurrence of the daily one. When the Calendar app shows it, open the Report again.
  - Expected: the hidden one stays away, the others have moved. Outlook itself is unchanged.
- [ ] **4b.6** Turn Wi-Fi off, quit and start Timetrack, and open the Report.
  - Expected: the events are still there.
- [ ] **4b.7** With *Track Microsoft Teams meetings* on, take part in a Teams meeting of your calendar for a few minutes. Afterwards make an unscheduled call.
  - Expected: the question is filled in with the event's title, or offers several when they overlap. After Return, the event has disappeared from the second layer. The unscheduled call is asked about with "Meeting: ".
- [ ] **4b.8** Install a newer build and open the Report.
  - Expected: the events are still there. If macOS has to ask again, the Report says so, and "Allow Access…" lets it ask; no prompt appears by itself.
- [ ] **4b.9** Choose "Disconnect". Open *Settings › General › Introduction › Show Again*, go to "Do you have many meetings?", connect there and switch the question about Teams.
  - Expected: the events disappear and come back, without those taken over or hidden, and from the same calendars as before. The page says "Connected", and Settings shows the same for both.
- [ ] **4b.10** Under *Settings › Calendar*, turn the private calendar on and the Exchange one off, with the Report open. Quit and start Timetrack.
  - Expected: the Report shows the private event at once and those of Exchange no longer, also after the start. Turning Exchange on again brings its events back, without those taken over or hidden.
- [ ] **4b.11** Select an event in the Report's Week and turn *Show calendar events* off. Press the Delete key, and turn it on again under *Settings › Report*.
  - Expected: the events disappear, Planned Entries stay, and Time Entries that were beside an event have the full width. The Delete key hides nothing: all events come back, and the checkbox in the Report is on again. The Month has no such checkbox.

## 5. Widgets

- [ ] **5.1** Right-click the desktop, choose *Edit Widgets* and add Timetrack's "Now" (small) and "Today" (small and medium).
  - Expected: the gallery shows both with examples; on the desktop they show the real state.
- [ ] **5.2** Start `Widget test @Acme`, wait two minutes, then stop.
  - Expected: "Now" shows the Activity, its Project and a duration that counts every minute, then "Not tracking". "Today" agrees with today's total in Timetrack's menu.
- [ ] **5.3** Open the Report at another week. Click "Today", then "Now".
  - Expected: the Report shows today as a Day; the Input Line opens.
- [ ] **5.4** With the Input Line open, type `Half a sent` and click "Now".
  - Expected: the Input Line is open and still contains `Half a sent`.
- [ ] **5.5** Start tracking and quit Timetrack from its menu. After a look at the widgets, click "Now".
  - Expected: "Now" shows "Not tracking". The click starts Timetrack; if a minute has passed, it also asks about the Away Time. Answer it and stop.
- [ ] **5.6** Leave Timetrack running without tracking until the next day, and look at the widgets before you use Timetrack.
  - Expected: "Today" shows 0:00 and the new Day's Target Hours.

## 6. Report with mouse and trackpad

Create Time Entries on two earlier Days of one week, last week if this one is too young, by a double-click on empty space: on Day A 9:00–10:00, 10:00–10:05, 10:05–11:00 and 13:00–14:00, on Day B 9:00–10:00 and 10:30–11:30.

- [ ] **6.1** In the Week, drag with the **mouse** over empty space of Day A from about 15:00 to 16:30 and release.
  - Expected: a dashed frame follows in quarter hours and shows its times. "New Time Entry" opens with them; "Create" adds the block there.
- [ ] **6.2** Look at 10:00–10:05 and its neighbours, and click each.
  - Expected: blocks that would cover each other are side by side; each click selects the block under the pointer.
- [ ] **6.3** Drag the lower edge of 13:00–14:00 down past the next block, then its upper edge up past the previous block.
  - Expected: the pointer shows a resize arrow at the edges. The block stops at its neighbours and never overlaps them: it is now 11:00–15:00.
- [ ] **6.4** Drag the lower edge of the same block up past its start. Then press ⌘Z until it is 13:00–14:00 again.
  - Expected: it stops at 11:15, that is, at 15 minutes.
- [ ] **6.5** Move 13:00–14:00 to a free place on Day B, then onto a block there, then into the gap of 30 minutes, then past the top and bottom of the Day.
  - Expected: it goes only where it fits and stays at its last place otherwise. It keeps its length and stays within the Day.
- [ ] **6.6** Drag a block and press Esc before releasing.
  - Expected: it returns to its old place, and no editor opens.
- [ ] **6.7** Start tracking. On today, try to drag the running block, its upper and its lower edge, and drag a finished block and a new one past the red line.
  - Expected: only the upper edge of the running block moves. Nothing goes past the present time.
- [ ] **6.8** On two free Days before today, create a Time Entry from 12:00 to 11:00 on the next Day. Drag its lower edge down to about 15:00.
  - Expected: it stops at 12:00, that is, after 24 hours.
- [ ] **6.9** Repeat 6.1, 6.3 and 6.5 in the **Day** view, once with the mouse and once with the trackpad.
  - Expected: the same, within the one Day.
- [ ] **6.10** Open a Time Entry by a double-click and type the year 1999 in "Start". Do the same in "New Day Off…" (right-click a Day's header).
  - Expected: neither can be saved with that date; the field corrects it, or a notice explains it.
- [ ] **6.11** Swipe horizontally with two fingers in Day, Week and Month, then scroll vertically and diagonally. With the mouse, scroll with Shift held.
  - Expected: one swipe moves by exactly one period; with natural scrolling, a swipe to the left shows the next one. Mostly vertical scrolling never changes the period.
- [ ] **6.12** In the editor, change times so that there is a gap of 10 minutes between two Time Entries. Then move another block, delete one with the Delete key, use "Fill Gaps…" and enter a Day Off. Press ⌘Z four times.
  - Expected: the Edit menu names each step, and each is taken back, latest first.
- [ ] **6.13** On today, drag over empty space in the future and create `Plan A @Acme`. Drag it to tomorrow and back, resize it, and create a second one that overlaps it.
  - Expected: the editor is called "New Planned Entry" and says that it does not count as tracked time. Planned Entries are paler, may overlap, and the tracked time beside the calendar does not change.
- [ ] **6.14** Create a Planned Entry in the future and move it over tracked time of Day A. Click and right-click it at its right, then choose "Take Over…".
  - Expected: it stays visible beside the narrower Time Entries. The preview names each Time Entry that changes. After "Take Over", the times are as shown, and one ⌘Z restores everything.
- [ ] **6.15** Start tracking. Create a Planned Entry from about 15 minutes ago to 30 minutes from now, open it by a double-click and choose "Take Over…" in the editor.
  - Expected: the editor closes and the preview opens. Afterwards it runs from its planned start, and the menu bar menu shows "booked until" its end. One in the future offers no "Take Over…".

## 7. Project Summaries

- [ ] **7.1** Turn Apple Intelligence off in *System Settings › Apple Intelligence & Siri*. In the Report's Week, click "Summarize".
  - Expected: the Activities are listed as bullet points, and a notice says that Apple Intelligence is turned off.
- [ ] **7.2** Turn Apple Intelligence on, and click "Summarize" at once.
  - Expected: "Model is being prepared…" with "Cancel" while macOS prepares the model; the summaries follow by themselves. If the model is ready at once, write "not seen" behind this step; `--summarize preparing` ([launch options](agents/snapshots.md#report)) at least shows the notice.
- [ ] **7.3** Read the result with the model ready.
  - Expected: written summaries have replaced the lists of 7.1, never with more bullet points than Activities, in the language chosen in *Settings › Report*.
- [ ] **7.4** Turn off *Settings › Report › Summarize with AI*, add a Time Entry with a new Activity and click "Summarize". Turn the setting on again.
  - Expected: the affected card lists its Activities, without a notice; the others stay.
- [ ] **7.5** With [Ollama](https://ollama.com) running on this Mac and a model installed, choose *Settings › Report › Language Model › Ollama* and select the model. Add a Time Entry with a new Activity and click "Summarize"; meanwhile, use the Report.
  - Expected: no warning in Settings, and macOS asks for nothing. The Report stays usable while the model loads, and the affected card gets a written summary; the others stay.
- [ ] **7.6** Quit Ollama, add another Activity and click "Summarize". Start Ollama and click it again.
  - Expected: first the Activities are listed, with a notice that Ollama cannot be reached; then a written summary replaces the list. The Apple model writes nothing.
- [ ] **7.7** Enter the address of Ollama on another computer in the network (there, `OLLAMA_HOST=0.0.0.0`), by IP address and by `.local` name.
  - Expected: Settings warn that Activities are sent to that computer. macOS asks once for access to the local network, with Timetrack's explanation; after allowing it, that computer's models are listed (click "Try Again" if needed).
- [ ] **7.8** Signed in to Ollama, install a cloud model (`ollama pull <name>`, from ollama.com/search?c=cloud), select it and click "Summarize" with something to summarize.
  - Expected: the list marks it "(cloud)", Settings warn that Activities are sent to Ollama's servers, and it writes a summary. Choose Apple Intelligence again afterwards.

## 8. Unsaved text when logging out

Leave each text unsaved. Log out with the Apple menu.

- [ ] **8.1** In the Report, double-click a Project Summary, change it, and log out. Click "Cancel" in the question.
  - Expected: "Save your changes to Project Summaries?" names the Project and the Day. After "Cancel" you are still logged in, and the text is still in the editor.
- [ ] **8.2** Log out again and click "Save". If macOS has given up meanwhile, log out once more. Log in.
  - Expected: no second question, and the Project Summary contains your text.
- [ ] **8.3** Choose *Manage Projects…*, change the description of `Beta`, close no window and log out. Click "Discard". Log in.
  - Expected: "Save the changes to “Beta”?" appears in front. After logging in, `Beta` has its old description.
- [ ] **8.4** In the Report, double-click empty space in the Timeline, type `Half a sent` and log out. Click "Cancel" in the question.
  - Expected: "Discard the new Time Entry?" (or "Planned Entry") names the text. After "Cancel" you are still logged in, and the popup is open with the text and its times.
- [ ] **8.5** Click elsewhere in the Report, then on its red close button, and "Cancel" each time. Switch to another app and back. Click elsewhere once more and choose "Discard".
  - Expected: each click only asks; the Report stays open. Switching asks nothing, and the text is still there. "Discard" closes the popup.
- [ ] **8.6** Open the popup again and click elsewhere without typing. Open it once more, type something and press Esc.
  - Expected: it closes both times, without a question.

## 9. Full disk

A small disk image is mounted over the data folder, so that only Timetrack runs out of space. A link to a disk elsewhere would not do: the sandboxed app could not follow it. Quit Timetrack, then in Terminal (allow access to Timetrack's data and the volume if macOS asks):

```sh
hdiutil create -size 20m -fs APFS -volname TimetrackTest ~/TimetrackTest.dmg
hdiutil attach ~/TimetrackTest.dmg
data="$HOME/Library/Containers/de.habbo656.timetrack/Data/Library/Application Support/Timetrack"
cp -R "$data/" /Volumes/TimetrackTest/
hdiutil detach /Volumes/TimetrackTest
hdiutil attach -mountpoint "$data" ~/TimetrackTest.dmg
```

"Fill" and "free" below are:

```sh
# Fill ("No space left on device" is right)
dd if=/dev/zero of="$data/fill1" bs=64k; dd if=/dev/zero of="$data/fill2" bs=512
# Free
rm "$data/fill1" "$data/fill2"
```

- [ ] **9.1** Open Timetrack and start `Before @Acme`. **Fill**, then start `After @Beta`.
  - Expected: a hint says "Tracking was not started: the change could not be saved." `Before` still runs in the menu bar.
- [ ] **9.2** Change *Settings › Report › Round durations to*, and move a block in the Report.
  - Expected: a hint each time. The setting returns to its old value, the block to its old place.
- [ ] **9.3** Lock for 4 minutes, unlock and click "Apply".
  - Expected: the question appears although nothing can be saved. After "Apply", a hint says that the answer could not be saved, and the dialog stays open.
- [ ] **9.4** **Free** and click "Apply" again.
  - Expected: the dialog closes, and the Report shows what you chose.
- [ ] **9.5** Stop, quit Timetrack, **fill** and open Timetrack.
  - Expected: "Timetrack cannot open its data." and it quits; or it opens with all data. It never opens empty.
- [ ] **9.6** Quit Timetrack if it runs, **free** and open it.
  - Expected: all data is there.
- [ ] **9.7** Quit Timetrack and eject the disk image, which uncovers the real folder. Open Timetrack.

  ```sh
  hdiutil detach "$data" && rm ~/TimetrackTest.dmg
  ```

  - Expected: the data from before this part.

## 10. VoiceOver and keyboard

VoiceOver's own keys are ⌃⌥ plus another key, so ⌃⌥Space is also its "press". ⌘F5 turns VoiceOver on and off; "VO" below is ⌃⌥ or Caps Lock.

- [ ] **10.1** Turn VoiceOver on and press ⌃⌥Space on a button, e.g. in System Settings.
  - Expected: note whether VoiceOver presses the button, the Input Line opens, or both. If they get in each other's way, file it, and record another shortcut for this part.
- [ ] **10.2** Input Line: open it, type two letters of an earlier Activity, press ↓ twice, then type `@` in a new text. Submit only `@Acme`.
  - Expected: you hear the prompt or the running Activity, each selected suggestion with its Project, the Projects, and why Return was refused.
- [ ] **10.3** Away Time: lock for 4 minutes and unlock. Without the mouse, press Tab through all choices, choose "New Activity:" with Space, press Tab to its text field and type a text. Go on to "Existing Activity:" in the same way and pick from its popup. Change a choice under "Afterwards" with the arrow keys, and apply with Return.
  - Expected: you hear the dialog, and each choice with its name, e.g. "Last Activity: Desk work, Acme", and whether it is chosen. Tab alone changes no choice. Nothing needs the mouse.
- [ ] **10.4** Report, Week: go with VO-arrow keys through the toolbar, the Days, the blocks and the list. Press VO-Space on a block, and open its actions with VO-⌘-Space.
  - Expected: blocks are read Day by Day with Activity, times and Project. VO-Space opens the editor, and "Select" is among the actions. In the Month, a Day tells its date, time and Projects.
- [ ] **10.5** Projects and Settings: go through all controls, also the colours and every tab of Settings.
  - Expected: each control has a name that tells what it does.
- [ ] **10.6** Start an Activity and stop it within the same minute.
  - Expected: VoiceOver reads the hint. Turn VoiceOver off.
- [ ] **10.7** Turn on *System Settings › Keyboard › Keyboard navigation*. In the Report's Week, press Tab until the focus is in the Timeline, and go on from block to block.
  - Expected: you can **see** which block has the focus. Space selects it, and Return then opens it.
- [ ] **10.8** With "Keyboard navigation" still on, use the Away Time dialog, Projects and Settings without the mouse. Turn it off afterwards.
  - Expected: every control can be reached and used, and the focus is always visible.

## 11. Language, appearance and clock

- [ ] **11.1** In *System Settings › General › Language & Region*, change the whole account to the other language (English or German), log out and in.
  - Expected: Timetrack's menu, all windows and hints, the reminder with its button, and the widgets with their gallery are in that language, and no text is cut off.
- [ ] **11.2** Switch between light and dark in *System Settings › Appearance* while the Report, the Input Line and the widgets are visible.
  - Expected: all of them follow at once and stay readable, also the menu bar icon and the app icon.
- [ ] **11.3** Switch "24-hour time" in *Language & Region*, and open Timetrack again.
  - Expected: the Timeline's hours, the times in blocks and editors and the Away Time dialog follow ("2 PM" or "14:00"; German words for the 12-hour clock may differ).
- [ ] **11.4** Switch language and clock back.

## 12. Launch at login

- [ ] **12.1** Turn *Settings › General › Launch at login* off, log out and in.
  - Expected: Timetrack is no longer in *System Settings › General › Login Items & Extensions*, and it does not start.
- [ ] **12.2** Turn it on again, log out and in.
  - Expected: it is listed and starts, without opening a window.
- [ ] **12.3** Switch Timetrack off or remove it **in System Settings**. Quit Timetrack, open it, and open *Settings › General*.
  - Expected: Timetrack does not turn itself on again in System Settings. Below "Launch at login" it says that you have to allow it there, and "Open Login Items" leads there. After allowing it, the notice is gone when Settings is opened again.

## 13. Update, move and uninstall

This part deletes the test data. "Remove everything" means the steps under *Uninstalling* in `README.md`.

- [ ] **13.1** Uninstall as `README.md` describes, first turning off "Launch at login". Log out and in.
  - Expected: all locations in the table can be deleted, Timetrack does not start, and no login item stays behind.
- [ ] **13.2** Install the **previous release** from its DMG. Create two Projects, Time Entries on two Days, a Project Summary edited by hand, a Day Off and other Target Hours. Change the rounding. Note the Week's totals and the Overtime Balance. Start tracking and quit.
  - Expected: it starts empty, with nothing from before.
- [ ] **13.3** Install the **new version** over it, choosing *Replace*, and open it 3 minutes after quitting.
  - Expected: macOS blocks the new version until you allow it. Then the question about the Away Time since quitting appears; choose "Discard" and "Stop tracking". Everything from 13.2 is there, with the same totals. *Settings › General* shows the new version.
- [ ] **13.4** Look into `~/Library/Containers/de.habbo656.timetrack/Data/Library/Application Support/Timetrack`.
  - Expected: there is a folder `Backups/Before update …` if the data format changed since the previous release (`docs/adr/0011-versioned-store-schema.md`), otherwise none.
- [ ] **13.5** Check the shortcut, the reminder, the widgets and the login item after the update.
  - Expected: all work; macOS may ask for a permission again. System Settings lists Timetrack once.
- [ ] **13.6** For the first version after v0.3.0 only, instead of 13.3 to 13.5: install it over v0.3.0 and open it. Then bring the old data over as `README.md` describes under *Updating*.
  - Expected: it starts empty with the introduction, whose last page shows "Launch at login?" still on, and `~/Library/Application Support/Timetrack` is unchanged (`docs/adr/0013-sandboxed-app-without-the-app-store.md`). After copying, everything from 13.2 is there.
- [ ] **13.7** Quit Timetrack and move the data as `README.md` describes: on another Mac, or in the account "Timetrack Move" by way of `/Users/Shared`. Open Timetrack there.
  - Expected: Projects, times, Project Summaries, totals and settings are the same; shortcuts you changed are not. Changes can be saved and are there after quitting and opening again. The introduction does not open.
- [ ] **13.8** In "Timetrack Test", with "Launch at login" on, quit Timetrack and move the app to the Trash **without** turning the setting off. Empty the Trash, log out and in.
  - Expected: no error message. Note whether macOS still lists Timetrack under the login items, and compare it with what `README.md` says.

## 14. Decide, publish and clean up

- [ ] **14.1** Every step is ticked, has an issue or says why it was skipped. Decide whether the open issues block the release.
- [ ] **14.2** Publish as described in `docs/agents/release.md`.
- [ ] **14.3** Stop the server from step 0.4 if it still runs. In your own account, download the DMG from the release page, install it and open it.
  - Expected: macOS blocks it until you allow it. Your data is there (after v0.3.0 only once you copied it), and *Settings › General* shows the released version and build number.
- [ ] **14.4** In a test account with Homebrew, once the job *Update Homebrew tap* is done: `brew install --cask habbo656/tap/timetrack` (from the second release in the tap on, `brew upgrade` over the previous one while Timetrack runs), open Timetrack, then `brew uninstall --cask --zap timetrack`.
  - Expected: macOS blocks the app after the installation and after the upgrade until you allow it; the upgrade quits the running app. Afterwards, the locations in `README.md` are gone, except perhaps empty folders in `Containers`.
- [ ] **14.5** Turn "Launch at login" on again if you use it. Delete the test accounts, copies in `/Users/Shared` and the ZIP file from step 0.3. Keep the copy of your data for a while.
- [ ] **14.6** If you do **not** release: delete `/Applications/Timetrack.app`, unpack the ZIP file from step 0.3 there, and turn "Launch at login" on again.

## German words

In the order of the plan. Timetrack:

| English | German |
|---|---|
| Settings | Einstellungen |
| General | Allgemein |
| Launch at login | Bei der Anmeldung starten |
| Quit Timetrack | Timetrack beenden |
| Allow Notifications | Mitteilungen erlauben |
| It is running! | Läuft! |
| Allowed | Erlaubt |
| Version | Version |
| Menu Bar Shows | Menüleiste zeigt |
| Running Duration | Laufende Dauer |
| Time Tracking | Erfassung |
| Assign Away Time without asking if shorter than | Abwesenheit ohne Nachfrage zuordnen, wenn kürzer als |
| Remind me when nothing is tracked | Erinnern, wenn nichts erfasst wird |
| Open Input Line | Eingabezeile öffnen |
| Introduction | Einführung |
| Show Again | Erneut anzeigen |
| Start your first Activity | Starte deine erste Aktivität |
| Welcome back | Willkommen zurück |
| Last Activity: | Letzte Aktivität: |
| New Activity: | Neue Aktivität: |
| Discard | Verwerfen |
| Afterwards | Danach |
| Keep tracking | Weiter erfassen |
| Stop tracking | Erfassung stoppen |
| Book Until | Buchen bis |
| booked until | gebucht bis |
| Apply | Übernehmen |
| First reminder after | Erste Erinnerung nach |
| Repeat every | Wiederholen alle |
| Nothing is being tracked | Es wird nichts erfasst |
| Start (button of the reminder) | Starten |
| Track Microsoft Teams meetings | Besprechungen in Microsoft Teams erfassen |
| Teams meeting | Teams-Besprechung |
| Part of “Desk work” | Gehört zu „Desk work“ |
| Calendar (tab of Settings) | Kalender |
| Connect… | Verbinden … |
| Disconnect | Trennen |
| Allow Access… | Zugriff erlauben … |
| Open System Settings… | Systemeinstellungen öffnen … |
| Hide | Ausblenden |
| Now | Jetzt |
| Today | Heute |
| Not tracking | Keine Erfassung |
| Report | Bericht |
| New Time Entry | Neuer Zeiteintrag |
| Create | Anlegen |
| New Planned Entry | Neuer geplanter Eintrag |
| Take Over… | Übernehmen … |
| New Day Off… | Neuer freier Tag … |
| Fill Gaps… | Lücken füllen… |
| Summarize | Zusammenfassen |
| Summarize with AI | Mit KI zusammenfassen |
| Language Model | Sprachmodell |
| Try Again | Erneut versuchen |
| (cloud) | (Cloud) |
| Model is being prepared… | Modell wird vorbereitet … |
| Cancel | Abbrechen |
| Save | Sichern |
| Save your changes to Project Summaries? | Änderungen an Projektzusammenfassungen sichern? |
| Manage Projects… | Projekte verwalten … |
| Save the changes to “…”? | Änderungen an „…“ sichern? |
| Tracking was not started: the change could not be saved. | Die Erfassung wurde nicht gestartet: Die Änderung konnte nicht gespeichert werden. |
| Round durations to | Dauern runden auf |
| Timetrack cannot open its data. | Timetrack kann seine Daten nicht öffnen. |
| Select | Auswählen |
| Open Login Items | Anmeldeobjekte öffnen |
| Start (field of an editor) | Beginn |

macOS 27:

| English | German |
|---|---|
| Privacy & Security › Open Anyway | Datenschutz & Sicherheit › Dennoch öffnen |
| General › Login Items & Extensions | Allgemein › Anmeldeobjekte & Erweiterungen |
| Lock Screen | Sperrbildschirm |
| Keyboard › Input Sources › Edit… | Tastatur › Eingabequellen › Bearbeiten … |
| Keyboard Shortcuts… | Tastaturkurzbefehle … |
| Select next source in Input menu | Nächste Quelle aus dem Eingabemenü auswählen |
| Notifications › Allow notifications | Mitteilungen › Mitteilungen erlauben |
| Alert Style › Persistent | Hinweisstil › Dauerhaft |
| Keyboard navigation | Tastaturnavigation |
| 24-hour time | 24 Stunden |
