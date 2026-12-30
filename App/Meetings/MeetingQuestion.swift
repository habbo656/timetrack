import Foundation
import TimetrackCore

/// The question about a Teams meeting that ended, asked in the Input Line (#46).
struct MeetingQuestion {
    /// The description a meeting is tracked under until the user names it.
    static var placeholder: String { String(localized: "Teams meeting", comment: "Activity of a meeting the user has not named") }

    /// What the Input Line starts with, so that the user need not type it; it also finds the earlier meetings.
    static var prefix: String { String(localized: "Meeting: ", comment: "Start of a meeting's description, filled in; ends with a space") }

    let meeting: TimeEntryValue
    /// The Activity the meeting interrupted, which it may have been part of.
    let interrupted: ActivityValue?

    /// `nil` for a meeting that needs no question, since it was named by hand. A booked one may still run after its call.
    init?(_ entry: TimeEntry, interrupted: Activity? = nil) {
        guard entry.activity?.descriptionText == Self.placeholder, entry.activity?.project == nil,
              let meeting = TimeEntryValue(entry) else { return nil }
        self.meeting = meeting
        self.interrupted = interrupted.map(ActivityValue.init)
    }

    /// "14:50–15:15 (0:25)", with "1 of 2" when there are several.
    func details(position: Int, count: Int) -> String {
        let minutes = Int((meeting.end ?? LaunchOptions.now).timeIntervalSince(meeting.start) / 60)
        let time = "\(Format.time(meeting.start))–\(Format.end(meeting.end)) (\(Format.duration(minutes: minutes)))"
        guard count > 1 else { return time }
        return "\(time) · \(String(localized: "\(position) of \(count)", comment: "Which of several questions about meetings"))"
    }
}

/// A Calendar Event the meeting may have been.
struct MeetingEvent {
    let event: CalendarEvent
    /// Chosen last time for an event of the same series.
    let project: ProjectValue?
    /// Whether most of the longer one's time is shared. A short call during a long event is probably something else, so
    /// that event is offered, but not filled in.
    let isLikely: Bool

    /// As it can be typed: a word with an "@" in front would name a Project.
    var title: String {
        event.title.split(separator: " ").map { word in
            let name = word.drop { $0 == "@" }
            return String(name.isEmpty ? word : name)
        }.joined(separator: " ")
    }

    /// What it fills in. The space behind the Project keeps the list of Projects closed.
    var text: String { project.map { "\(title) @\($0.name) " } ?? title }

    var timeRange: String { "\(Format.time(event.start))–\(Format.time(event.end))" }
}

extension AppStore {
    /// The events at the time of a meeting, the best match first.
    func meetingEvents(during meeting: TimeEntryValue) -> [MeetingEvent] {
        let end = max(meeting.end ?? LaunchOptions.now, meeting.start)
        let interval = DateInterval(start: meeting.start, end: end)
        return projectBook.calendarEvents(during: interval).map {
            let shared = $0.interval.intersection(with: interval)?.duration ?? 0
            return MeetingEvent(event: $0, project: data.project(projectBook.preselectedProject(for: $0)?.id),
                                isLikely: shared * 2 >= max($0.interval.duration, interval.duration))
        }
    }

    /// Names a tracked meeting; without an answer it stays under the placeholder and No Project. The `event` it was counts
    /// as taken over.
    func nameMeeting(_ id: TimeEntryValue.ID, description: String, projectID: ProjectValue.ID?, event: CalendarEvent?) {
        attempt {
            try editHistory(undoName: String(localized: "Name Meeting", comment: "Undo menu item's action")) { book in
                guard let entry = book.timeEntry(id) else { return }
                try book.nameMeeting(entry, description, project: projectID.flatMap(book.project), event: event)
            }
        }
    }

    /// Makes the meeting part of the Activity it interrupted. When that is gone, the meeting stays as it is.
    func assignMeeting(_ id: TimeEntryValue.ID, to activityID: ActivityValue.ID) {
        attempt {
            try editHistory(undoName: String(localized: "Assign Meeting", comment: "Undo menu item's action")) { book in
                guard let entry = book.timeEntry(id), let activity = book.activity(activityID) else { return }
                try book.assign(entry, to: activity)
            }
        }
    }

    /// As in the Input Line, but neither `stop` nor the prefix alone is a description.
    func parseMeeting(_ text: String) -> Result<InputLineCommand, InputLineRejection> {
        parseActivity(text, keeping: nil).flatMap { activity in
            if activity.description == MeetingQuestion.prefix.trimmingCharacters(in: .whitespaces) { return .failure(.missingDescription) }
            return .success(.start(description: activity.description, projectID: activity.project?.id))
        }
    }

    /// Behind the prefix, earlier meetings matching the rest; all Activities once the user has deleted it.
    func meetingSuggestions(for text: String) -> [InputLineModel.Suggestion] {
        let prefix = MeetingQuestion.prefix
        if text.hasPrefix(prefix) { return suggestions(for: String(text.dropFirst(prefix.count)), startingWith: prefix) }
        return suggestions(for: text).filter { $0.description != MeetingQuestion.placeholder }
    }

    /// Tracks demo meetings within the running demo Time Entry, whose Activity continues after them. Only in isolated runs.
    func simulateMeetings(_ option: LaunchOptions.Meeting) -> [MeetingQuestion] {
        guard LaunchOptions.usesIsolatedStore, let activity = projectBook.runningTimeEntry?.activity else { return [] }
        let description = activity.descriptionText, project = activity.project, now = LaunchOptions.now
        // Earlier ones to suggest, in yesterday's lunch break.
        for (minute, title, name) in [(30, "Sprint planning", "Acme"), (45, "Team standup", "Internal")] {
            guard let yesterday = data.calendar.date(byAdding: .day, value: -1, to: now),
                  let start = data.calendar.date(bySettingHour: 12, minute: minute, second: 0, of: yesterday) else { continue }
            _ = try? projectBook.createTimeEntry(MeetingQuestion.prefix + title, project: projectBook.projects.first { $0.name == name },
                                                 start: start, end: start.addingTimeInterval(15 * 60))
        }
        // In minutes before now; the demo Time Entry runs for 40.
        let times: [(start: Double, end: Double)] = option == .several ? [(35, 25), (20, 5)] : [(30, 5)]
        defer { projectBook.clock = { LaunchOptions.now } }
        var meetings: [MeetingQuestion] = []
        for time in times {
            projectBook.clock = { now.addingTimeInterval(-time.start * 60) }
            start(description: MeetingQuestion.placeholder, projectID: nil)
            let id = projectBook.runningTimeEntry?.id
            projectBook.clock = { now.addingTimeInterval(-time.end * 60) }
            start(description: description, projectID: project?.id)
            if let meeting = id.flatMap(projectBook.timeEntry).flatMap({ MeetingQuestion($0, interrupted: activity) }) { meetings.append(meeting) }
        }
        return meetings
    }
}
