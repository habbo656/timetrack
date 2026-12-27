import AppKit

enum VoiceOver {
    /// Speaks what changes away from the keyboard focus, such as the selected row of a list under a text field.
    @MainActor
    static func announce(_ text: String) {
        guard !text.isEmpty else { return }
        NSAccessibility.post(element: NSApp.keyWindow ?? NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
