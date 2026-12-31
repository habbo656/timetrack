import AppKit
import Testing
@testable import TimetrackCore

struct DiskFull: Error {}

@MainActor
final class TestClock {
    var now = LaunchOptions.now
}

/// The app's state on an in-memory store with a history of its own. On Wednesday, 2026-12-16: "Fix login" @Acme 9:00–10:00,
/// "Read mail" 10:00–10:30, a gap of 10 minutes, "Write report" 10:40–12:00 and "Fix login" @Acme running since 14:00; it is 15:00.
@MainActor
final class TestApp {
    let clock = TestClock()
    let book: ProjectBook
    let store: AppStore
    /// Not connected at first.
    let calendarProvider = SimulatedCalendar(events: [])
    let acme: UUID
    let website: UUID
    let legacy: UUID
    let calendar = Calendar.timetrack
    /// The messages about failed saves.
    private(set) var failures: [String] = []

    init() throws {
        try #require(LaunchOptions.usesIsolatedStore)
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: "Acme Portal", colorHex: "#3B82F6").id
        website = try book.createProject(name: "Website", description: nil, colorHex: "#F59E0B").id
        let archived = try book.createProject(name: "Legacy", description: nil, colorHex: "#8B5CF6")
        try book.archive(archived)
        legacy = archived.id
        let history = [(9, 0, "Fix login @Acme"), (10, 0, "Read mail"), (10, 30, "stop"), (10, 40, "Write report"), (12, 0, "stop"),
                       (14, 0, "Fix login @Acme")]
        for (hour, minute, text) in history {
            clock.now = Self.at(hour, minute)
            try book.submitInputLine(text)
        }
        clock.now = LaunchOptions.now
        store = AppStore(projectBook: book, summaryGenerator: SimulatedGenerator(state: .available),
                         ollama: SimulatedOllama(state: .reachable),
                         calendarProvider: calendarProvider)
        store.onSaveFailure = { [unowned self] in failures.append($0) }
    }

    static func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.timetrack.date(bySettingHour: hour, minute: minute, second: 0, of: LaunchOptions.now)!
    }

    var today: Date { calendar.startOfDay(for: LaunchOptions.now) }

    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

    /// Every Time Entry as "9:00–10:00 Fix login @Acme", by start.
    var history: [String] {
        func time(_ date: Date) -> String {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return "\(parts.hour!):" + String(format: "%02d", parts.minute!)
        }
        return book.timeEntries.sorted { $0.start < $1.start }
            .map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity.map(book.inputText) ?? "?")" }
    }

    func entry(at hour: Int, _ minute: Int = 0) throws -> TimeEntryValue {
        try #require(book.timeEntries.first { $0.start == Self.at(hour, minute) }.flatMap(TimeEntryValue.init))
    }

    /// Runs `body` while every save fails.
    func whileSavingFails(_ body: () throws -> Void) rethrows {
        book.simulatedSaveFailure = DiskFull()
        defer { book.simulatedSaveFailure = nil }
        try body()
    }

    var model: ReportModel {
        ReportModel(data: store.data, book: book, historyRevision: store.historyRevision, openedAt: LaunchOptions.now,
                    roundingGridMinutes: 15, showsCalendarEvents: store.settings.showsCalendarEvents)
    }
}

/// Lets tasks started on the main actor run until `condition` holds.
@MainActor
func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1000 where !condition() { await Task.yield() }
    return condition()
}

/// The keyboard in an Input Line.
extension NSPanel {
    func field() throws -> NSTextField {
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        layoutIfNeeded()
        return try #require(contentView.flatMap(find))
    }

    func type(_ text: String) throws {
        let field = try field()
        if field.currentEditor() == nil { makeFirstResponder(field) }
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: (editor.string as NSString).length, length: 0))
    }

    func press(_ character: String, _ keyCode: UInt16) throws {
        let field = try field()
        if field.currentEditor() == nil { makeFirstResponder(field) }
        sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: windowNumber, context: nil,
            characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode)))
    }
}
