import Observation

/// A long text of the Settings while it is edited, such as the Summary Prompt. It is stored when the user leaves the editor
/// and lives as long as the app, so that a text that could not be stored is still there.
@MainActor
@Observable
final class SettingText {
    /// As typed.
    var text: String {
        didSet { if text != oldValue { hasFailed = false } }
    }
    /// What the app uses.
    private(set) var stored: String
    /// The typed text could not be stored: the user can try again or discard it.
    private(set) var hasFailed = false
    @ObservationIgnored private let read: () -> String
    @ObservationIgnored private let store: (String) -> Bool

    /// `store` tells the user about a failure and returns whether it succeeded.
    init(read: @escaping () -> String, store: @escaping (String) -> Bool) {
        self.read = read
        self.store = store
        let current = read()
        stored = current
        text = current
    }

    var isChanged: Bool { text != stored }

    /// Returns whether the typed text is the stored one now; otherwise it stays as typed.
    @discardableResult
    func commit() -> Bool {
        guard isChanged else { return true }
        guard store(text) else {
            hasFailed = true
            return false
        }
        hasFailed = false
        stored = read()
        text = stored
        return true
    }

    func discard() {
        text = stored
    }

    /// The stored text may have changed, since a default follows the summary language. What the user is typing stays.
    func reload() {
        let wasChanged = isChanged
        stored = read()
        if !wasChanged { text = stored }
    }
}
