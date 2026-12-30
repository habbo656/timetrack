# timetrack

A personal Mac app for logging working hours, assigning them to projects, and producing a daily summary per project.

## Language

**Project**:
Something the user works for, maintained as a list in the app; the unit the daily summary groups by. Its name is a single word, written as `@Name` in the input line; an optional description gives a longer designation shown next to the name.
_Avoid_: Client, customer, category

**Activity**:
A description of work, optionally assigned to one Project. The same description with the same Project is the same Activity, however often it is started. An Activity exists as long as it has Time Entries: it disappears with its last one.
_Avoid_: Task, job, Tätigkeit

**Time Entry**:
One continuous interval of tracked time belonging to exactly one Activity. Every start of tracking creates a new Time Entry; at most one Time Entry is running at any moment, and Time Entries never overlap. Times are stored to the minute; a Time Entry stopped or switched by hand within the minute it started is discarded, and a brief hint names its Activity. When tracking stops automatically that early, it is kept until the user has decided about the Away Time, and discarded then unless it is extended. Entered or changed by hand, it starts on 1 January 2000 at the earliest and lasts at most 24 hours, the running one up to now; one that is longer already (left running, or merged) stays and can be shortened, not extended.
_Avoid_: Session, log, record

**Booking**:
A time until which the running Time Entry is booked ("Book Until" in the menu bar menu), for a time the user knows they will be busy away from the Mac. Until this booked end nothing stops tracking by itself: neither inactivity, a screen lock nor sleep; a Meeting is still tracked separately, and the booked Activity continues after it. The Time Entry stays an ordinary running one, so tracked time never lies in the future. When the user is still away at the booked end, the Away Time starts there; when they are back, tracking simply goes on, and inactivity counts from the booked end at the earliest. Starting another Activity or stopping ends it. It outlasts a shutdown or crash: the time up to the booked end counts as tracked.
_Avoid_: Reservation, appointment, planned time

**Planned Entry**:
Time the user intends to spend, with a start, an end, a description and optionally a Project; a second layer of the Timeline, drawn paler behind the Time Entries. It is no Time Entry and has no Activity: it counts nowhere as tracked time, may lie in the future and may overlap other Planned Entries and Time Entries. Creating an entry that ends in the future creates one. It never becomes tracked time by itself, also when its time has passed: the user takes it over or leaves it. When its Project is deleted, it stays, with No Project. Deleting one that spans midnight removes all of it, unlike a Time Entry. Its times have a Time Entry's limits: from 1 January 2000, at most 24 hours.
_Avoid_: Plan (in the UI), appointment, event, draft

**Take Over**:
Turning a Planned Entry or Calendar Event that has started into tracked time, with a preview of what changes. It wins over what was tracked: overlapped Time Entries are shortened or split, fully covered ones removed, and a running one goes on after it. One that has ended becomes a Time Entry; an ongoing one becomes the running Activity from its planned start, with a Booking until its planned end, and the one that was running ends. The Planned Entry disappears, and a Calendar Event is not offered again; undoing brings it and the tracked time back in one step.
_Avoid_: Convert, confirm, accept

**Input Line**:
The Spotlight-like field, opened by a global shortcut, where the user types an Activity with an optional `@Name` to start tracking it, or `stop` to stop.
_Avoid_: Quick entry, command bar, search field

**Away Time**:
The interval between tracking stopping automatically (inactivity, screen lock, sleep, shutdown or crash) and the user's return. After a shutdown or crash, tracking counts as stopped at the app's last heartbeat, which it records every minute while it runs, and the user returns at the next launch; when that heartbeat lies in the future, because the clock was ahead, the Away Time starts with the Time Entry. It does not matter how briefly the Activity was tracked before. On return the user assigns it to the last Activity, a new Activity or a chosen Activity, or discards it. Leaving again (inactivity, screen lock or sleep) before answering extends it to the latest return, however short the second absence is. During a Booking the user does not count as away: Away Time starts at the booked end at the earliest. An edit that contradicts an unanswered Away Time (the Time Entry the user left ends elsewhere, or time after it is tracked by hand) discards it.
_Avoid_: Idle time, break, pause

**Meeting**:
A call in the Microsoft Teams app, noticed by Teams using the microphone and tracked by itself as a Time Entry of its own once it has lasted 30 seconds, from its beginning; the preview before joining counts as part of it. Afterwards the Activity that ran before continues, and the Input Line asks what the Meeting was about: the user names it, if they like after a Calendar Event at that time, or makes it part of the Activity it interrupted, which then has one continuous Time Entry; until that is answered, its Activity has a placeholder as its description and No Project. Starting or stopping by hand during a Meeting wins: the rest of it is not tracked by itself. During a call the user counts as present: neither inactivity nor a screen lock stops tracking, and Away Time starts at its end at the earliest; sleep ends it. When it begins while an Away Time question is open, that Away Time stays as it is, and what the user chooses to keep tracking continues after the Meeting.
_Avoid_: Call, appointment, event

**No-timer Reminder**:
A notification shown when the user has been active for a while (default 10 minutes) with nothing tracking, repeated at an interval (default 30 minutes) while that lasts; its "Start" action opens the Input Line. Inactivity, a screen lock or sleep end the stretch of activity, and a pending Away Time question suppresses it.
_Avoid_: Nag, alert

**Introduction**:
The window that guides a new user through the first steps: creating Projects, starting the first Activity, whether it reads the Calendars and tracks Meetings, what the app does by itself, and whether it may send reminders and launch at login. It opens by itself once, at the first start without Projects and Time Entries; it can be skipped, and shown again from Settings.
_Avoid_: Onboarding, tour, wizard

**Day**:
A calendar day in local time. A Time Entry spanning midnight counts towards both Days, split at midnight; deleting it in the Report removes only the part on the chosen Day.

## Reporting

**Report**:
The view of tracked time over a period (Day, Week or Month), grouped by Day and, within each Day, by Project.
_Avoid_: Timesheet, overview, Auswertung

**Timeline**:
The in-app time grid of a Report's Day or Week, showing each Time Entry as a block. It always has 24 clock hours: when the clocks change, the skipped hour stays empty and the repeated hour is shown once. Blocks that would cover each other, such as a short Time Entry and the next one, are side by side. Planned Entries and Calendar Events lie behind the Time Entries, which are narrower where they overlap one, so that it stays visible and clickable at the right.
_Avoid_: Calendar (reserved for the user's calendars outside the app), schedule

**Regular Working Hours**:
The fixed part of a Day, 7:00 to 17:00, on which the Timeline is centred when it opens; unrelated to the Target Hours.
_Avoid_: Core hours, business hours

**Calendar**:
One of the user's calendars in macOS Calendar, outside the app. Once the user connects them in Settings, the app reads those chosen there and never changes them. Until the user chooses, these are the ones of Microsoft Exchange accounts, or all without such an account.
_Avoid_: Calendar for the Report's own views (Timeline, Month)

**Calendar Event**:
One event of a Calendar, or one occurrence of a recurring one, shown read-only in the Timeline's second layer with its title and times. All-day, cancelled and declined ones are left out. Like a Planned Entry, it counts nowhere as tracked time until the user takes it over; the title becomes the Activity's description. One taken over or hidden is not offered again. For a recurring one, the Project chosen last time is preselected. After a Meeting, the Input Line offers those that share at least half of the shorter one's time with it, and fills in a single one that covers about the same time; naming the Meeting after one takes it over.
_Avoid_: Appointment, meeting (a tracked call), Planned Entry

**No Project**:
The group in a Report that collects Activities without a Project; it is treated like a Project there, including its own Project Summary.
_Avoid_: Unassigned, Other

**Project Summary**:
Bullet points describing what was done for one Project on one Day, generated from its Activities (never more bullet points than Activities) and editable by the user. It is outdated once the Time Entries it was written from change (times, or the Activity's description or Project); the running one counts as changed when it ends. The language model writes it, or it is the Plain List when the model is unavailable or the user has turned it off ("Summarize with AI" in Settings, on by default). Switching that, or choosing another Language Model, changes no existing Project Summary. "Summarize" fills the missing and outdated ones of the Days shown and never touches one edited by hand. A single one can be created when it is missing, or regenerated, which replaces it, after a question when it was edited; if the user cancels waiting for the model, it stays as it is or missing.
_Avoid_: Description, notes, Zusammenfassung

**Language Model**:
What writes the Project Summaries: Apple Intelligence on this Mac (the default), or a model the user selects in Ollama at an address they enter, by default this Mac. When the chosen one is unavailable, the Plain List is written with the reason, never a summary by the other one. Choosing another one, its address or its model ends a run.
_Avoid_: AI (except in the setting "Summarize with AI"), engine, provider

**Cloud Model**:
A Language Model listed by Ollama that runs on Ollama's servers, even when Ollama itself runs on this Mac. It is marked in the list, and Settings warn that Activities are sent there.
_Avoid_: Remote model, online model

**Rounding Grid**:
The step in minutes (1, 5, 6, 10, 15, 30 or 60; default 15) to which a Report rounds each Project's time on a Day, halves rounded up; a Day's total is the sum of the rounded times, while Activities and Time Entries stay unrounded. A stored setting.
_Avoid_: Increment, precision

**Project Share**:
The part of the tracked time of a Day or of a whole period that one Project (or No Project) takes, from the times rounded per Day; the Month view draws it as a coloured bar per Day, the Report's list as one for the Week or Month.
_Avoid_: Percentage, ratio

**Project Total**:
One Project's (or No Project's) time over a whole Week or Month: the sum of its times rounded per Day, a hidden weekend included, so that all Project Totals add up to the tracked time. The Report's list shows them longest first.
_Avoid_: Project sum

**Show Weekend**:
The stored setting (default on) whether a Report's Week and Month show Saturday and Sunday.

**Show Calendar Events**:
The stored setting (default on) whether the Timeline shows Calendar Events, offered in the Report's Day and Week and in Settings while the Calendars are connected. Turning it off changes only the Timeline: Planned Entries stay visible, the Calendars stay connected, events hidden one by one stay hidden, and the Input Line still offers events after a Meeting.
_Avoid_: Hide (for a single Calendar Event)

**Fill Gaps**:
The Report's action (Day and Week) that closes short gaps between a Day's Time Entries: they meet in the middle, and neighbours of the same Activity become one Time Entry. Gaps of the Gap Limit or more, such as the lunch break, stay. It shows a preview first and can be undone like every other edit of Time Entries, Activities, Planned Entries and Days Off: one by one, latest first, until the app quits.
_Avoid_: Auto-fill, close gaps

**Gap Limit**:
The length in minutes (default 15) from which on Fill Gaps leaves a gap. A stored setting.

**Plain List**:
The Activities' descriptions, longest first and without durations, stored as the Project Summary when the language model is unavailable or turned off, by "Summarize" and for a single one, or when the user cancels "Summarize" waiting for the model. "Summarize" replaces it once the model is available and turned on, unless it was edited by hand.
_Avoid_: Fallback summary

**Summary Prompt**:
The user-editable instruction that tells the language model how to write Project Summaries. Changing it, or the summary language, makes no Project Summary outdated.

**Export Template**:
The user-editable text with variables and sections (`{{date}}`, `{{#projects}}…{{/projects}}`) by which "Copy" writes the Report's visible Days as Markdown; Days without tracked time are left out. Its default gives each Day its tracked time and Target Hours, its Projects with rounded duration and Project Summary and, except in the Month, a table of its Activities. Dates, fixed words and the default are in the summary language; one the user has changed stays as it is.
_Avoid_: Format, layout, Copy template

## Working hours

**Target Hours**:
The working time the user intends to work on a Day. Entered as hours per week with working days (default 40 h, Monday to Friday), over which the hours are spread evenly, and a "valid from" date: they apply from that Day on, earlier Days keep the Target Hours valid then. New ones replace those with the same or a later date. At most one change lies in the future, the planned change.
_Avoid_: Soll, quota, expected hours

**Day Off**:
A Day marked as vacation, holiday or sick leave; its Target Hours are zero. Days Off are entered as periods, first and last Day included; periods may overlap, so a holiday within a vacation stays a Day Off when the vacation is removed. The first Day is 1 January 2000 at the earliest. They are entered in the Report, which shows each period as a bar across its Days.
_Avoid_: Absence, leave

**Overtime Balance**:
The Opening Balance plus the running sum of tracked time (rounded as in the Report) minus Target Hours over all Days from a start date up to and including today, which counts with its full Target Hours. The start date is today at the latest; until the user sets it, it is the Day of the first Time Entry.
_Avoid_: Flextime, Gleitzeit, Überstundenkonto

**Opening Balance**:
The value of the Overtime Balance at the start of its start date, on top of which that Day already counts; positive, negative or zero (the default), exact to the minute and never rounded. The user sets it together with the start date, replacing the earlier ones, e.g. to carry the balance over from another system.
_Avoid_: Initial balance, carry-over, starting value

## German UI terms

The UI's German translation (String Catalog `App/Localizable.xcstrings`) uses these words for the terms above. They apply only to German UI text; code, docs and the _Avoid_ lists above stay English.

| Term | German UI |
|---|---|
| Report | Bericht |
| Project | Projekt |
| Activity | Aktivität |
| Time Entry | Zeiteintrag |
| Input Line | Eingabezeile |
| Away Time | Abwesenheit |
| Booking | Buchung ("Book Until": Buchen bis, "booked until": gebucht bis) |
| Planned Entry | Geplanter Eintrag |
| Take Over | Übernehmen |
| Calendar / Calendar Event | Kalender / Kalendertermin, short: Termin ("Hide": Ausblenden) |
| Introduction | Einführung |
| Meeting | Besprechung (the prefix of its description: "Meeting: ") |
| No Project | Ohne Projekt |
| No-timer Reminder | Erinnerung |
| Project Summary | Projektzusammenfassung |
| Day / Week / Month | Tag / Woche / Monat (Week title: "KW 51 · …") |
| Tracked / Target / Difference | Erfasst / Soll / Differenz |
| Overtime Balance | Überstundensaldo ("Start date": Stichtag) |
| Opening Balance | Anfangssaldo (in Settings: "Saldo zu Beginn des Tages") |
| Day Off | Freier Tag |
| Target Hours | Sollstunden ("valid from": gültig ab) |
| Summary Prompt | Prompt für Zusammenfassungen |
| Summarize with AI (setting) | Mit KI zusammenfassen |
| Language Model | Sprachmodell |
| Cloud Model | in the list: "(Cloud)" |
| Export Template | Exportvorlage |
| Fill Gaps | Lücken füllen |
