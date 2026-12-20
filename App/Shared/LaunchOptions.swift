import Foundation

/// Command-line options, used by the agent's UI feedback loop (see AGENTS.md, "See the UI").
enum LaunchOptions {
    /// `--now 2026-12-16T15:00:00` pins the app clock for mock data and views; otherwise the real time.
    static var now: Date {
        guard let value = value(after: "--now") else { return .now }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        formatter.timeZone = .current
        return formatter.date(from: value) ?? .now
    }

    /// `--report-period day|week|month` opens the Report in that period instead of the default Week.
    static var reportPeriod: ReportPeriod? {
        value(after: "--report-period").flatMap(ReportPeriod.init(argument:))
    }

    /// `--snapshot <window> <png-path>`: render the named window into a PNG and quit.
    static var snapshot: (window: String, path: String)? {
        guard let window = value(after: "--snapshot"), let path = value(after: "--snapshot", offset: 2) else { return nil }
        return (window, path)
    }

    private static func value(after flag: String, offset: Int = 1) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), args.count > index + offset else { return nil }
        return args[index + offset]
    }
}
