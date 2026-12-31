import AppKit

/// The question before unsaved text is lost.
enum UnsavedChanges {
    enum Answer { case save, discard, cancel }

    @MainActor
    static func alert(_ message: String, info: String = "") -> NSAlert {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: String(localized: "Save"))
        // Esc presses it whatever its title's language.
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Discard")).hasDestructiveAction = true
        return alert
    }

    /// For text that cannot be saved: whether the user discards it.
    @MainActor
    static func confirmsDiscarding(_ question: String, info: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = info
        // Esc presses it whatever its title's language.
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Discard")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func answer(_ response: NSApplication.ModalResponse) -> Answer {
        switch response {
        case .alertFirstButtonReturn: .save
        case .alertThirdButtonReturn: .discard
        default: .cancel
        }
    }
}
