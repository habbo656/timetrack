import SwiftUI
import TimetrackCore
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

extension SRGBColor {
    /// As the appearance of `environment` shows it.
    init(_ color: Color, in environment: EnvironmentValues) {
        let resolved = color.resolve(in: environment)
        self.init(red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue))
    }
}

extension Color {
    init(_ color: SRGBColor) { self.init(red: color.red, green: color.green, blue: color.blue) }
}

enum Format {
    /// "7:45"; with `signed`, "+0:15" / "−1:30".
    static func duration(minutes: Int, signed: Bool = false) -> String {
        DurationFormat.text(minutes: minutes, signed: signed)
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

    static func day(_ date: Date) -> String { period(first: date, last: date) }

    /// Why a Time Entry or Days Off starting before `earliest` are refused.
    static func tooEarlyNotice(earliest: Date) -> String {
        String(localized: "Dates before \(day(earliest)) cannot be used.", comment: "Notice in an editor; the first possible date")
    }

    /// The most hours `minutes(_:signed:)` accepts: far more than anyone enters; much more would overflow.
    static let maximalHours = 9999

    /// "38:30", "38.5", "38,5" or "38" as minutes; with `signed`, also after a minus, typed ("-") or as in `duration` ("−").
    static func minutes(_ text: String, signed: Bool = false) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if signed, let sign = text.first, "-−".contains(sign) {
            return minutes(String(text.dropFirst())).map { -$0 }
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2 {
            guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }), parts[1].count == 2,
                  let hours = Int(parts[0]), let minutes = Int(parts[1]), hours <= maximalHours, minutes < 60 else { return nil }
            return hours * 60 + minutes
        }
        guard text.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
              let hours = Double(text.replacingOccurrences(of: ",", with: ".")), hours <= Double(maximalHours) else { return nil }
        return Int((hours * 60).rounded())
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
