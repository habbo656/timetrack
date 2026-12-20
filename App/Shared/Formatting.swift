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

    /// The Project's name, or "No Project" for Activities without one.
    static func projectName(_ project: MockProject?) -> String {
        project?.name ?? String(localized: "No Project", comment: "Group of Activities without a Project")
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
