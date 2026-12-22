import SwiftUI
import TimetrackMockData

extension Color {
    /// Parses "#RRGGBB"; falls back to gray.
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x8E8E93
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }

    /// "#RRGGBB" in sRGB.
    var hex: String {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return "#8E8E93" }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent]
        return "#" + parts.map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }

    /// A Project's colour; gray for Activities without a Project.
    static func project(_ project: MockProject?) -> Color {
        project.map { Color(hex: $0.colorHex) } ?? .gray
    }
}

enum Format {
    /// "7:45"; with `signed`, "+0:15" / "−1:30".
    static func duration(minutes: Int, signed: Bool = false) -> String {
        let sign = minutes < 0 ? "−" : (signed ? "+" : "")
        let value = abs(minutes)
        return "\(sign)\(value / 60):" + String(format: "%02d", value % 60)
    }

    /// "Acme · Acme Portal" (name plus description, when it has one), or "No Project" for Activities without one.
    static func projectName(_ project: MockProject?) -> String {
        guard let project else { return String(localized: "No Project", comment: "Group of Activities without a Project") }
        return [project.name, project.description].compactMap { $0 }.joined(separator: " · ")
    }

    /// Stands in for the end of a running Time Entry, as in "14:40–now".
    static var now: String { String(localized: "now", comment: "End of a running Time Entry, as in 14:40–now") }

    /// The end of a Time Entry: its time, or "now" while running.
    static func end(_ end: Date?) -> String { end.map(time) ?? now }

    /// "21.12.2026 – 03.01.2027" in the user's date format; a single Day is just its date.
    static func period(first: Date, last: Date) -> String {
        let format = Date.FormatStyle.dateTime.day(.twoDigits).month(.twoDigits).year()
        return first == last ? first.formatted(format) : "\(first.formatted(format)) – \(last.formatted(format))"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
