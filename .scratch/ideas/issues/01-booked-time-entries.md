# Booked Time Entries

Status: needs-triage

Let the user extend the running Time Entry's end into the future (e.g. before walking into a meeting). Until that end is reached, no inactivity detection, no Away Time and no reminders; afterwards the same Activity keeps tracking normally. Starting another Activity before the booked end cuts the booked Time Entry short at that moment. Only the running Time Entry can be extended; no fully future entries.

Deferred from the MVP because it adds a special state to the core tracking logic; the Away Time dialog ("new Activity: Meeting") covers the same case after the fact.
