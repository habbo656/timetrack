/// A key with modifiers, in Carbon's numbers, as macOS reports its own shortcuts.
public struct KeyCombination: Hashable, Sendable {
    /// Carbon's modifier numbers; `function` is the Fn or Globe key.
    private static let control = 0x1000, option = 0x800, function = 0x20000

    /// F1 to F20, Help, Home, Page Up, Forward Delete, End, Page Down and the arrows: macOS sets `function` for them even
    /// when the Fn key is not part of the shortcut.
    private static let functionKeys: Set<Int> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
        114, 115, 116, 117, 119, 121, 123, 124, 125, 126,
    ]

    private static let space = 49

    /// macOS's own defaults for "Select the previous input source" and "Select next source in Input menu".
    static let inputSourceDefaults: Set<KeyCombination> = [
        KeyCombination(keyCode: space, modifiers: control), KeyCombination(keyCode: space, modifiers: control | option),
    ]

    /// macOS still reports F12 as in use, for the Dashboard it no longer has; the recorder accepts it for the same reason.
    static let f12 = KeyCombination(keyCode: 111, modifiers: 0)

    public let keyCode: Int
    public let modifiers: Int

    public init(keyCode: Int, modifiers: Int) {
        self.keyCode = keyCode
        self.modifiers = Self.functionKeys.contains(keyCode) ? modifiers & ~Self.function : modifiers
    }
}

/// The shortcuts macOS itself reacts to, which may therefore never reach the app (#104).
public struct SystemShortcuts {
    public enum Conflict: Sendable {
        /// macOS switches the input source, such as the keyboard layout.
        case inputSource
        case other
    }

    private let enabled: Set<KeyCombination>
    private let hasSeveralInputSources: Bool

    /// `enabled` leaves out the shortcuts switched off in System Settings.
    public init(enabled: Set<KeyCombination>, hasSeveralInputSources: Bool) {
        self.enabled = enabled
        self.hasSeveralInputSources = hasSeveralInputSources
    }

    /// What macOS uses the shortcut for; `nil` if it leaves it to the app.
    public func conflict(with shortcut: KeyCombination) -> Conflict? {
        guard enabled.contains(shortcut), shortcut != .f12 else { return nil }
        // macOS does not tell what a shortcut is for, so its defaults have to do.
        guard KeyCombination.inputSourceDefaults.contains(shortcut) else { return .other }
        // With a single input source there is nothing to switch to.
        return hasSeveralInputSources ? .inputSource : nil
    }
}
