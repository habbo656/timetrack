import AppKit

enum Clipboard {
    /// Replaces the clipboard's content by this plain text.
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
