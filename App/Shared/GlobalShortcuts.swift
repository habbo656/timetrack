import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import SwiftUI
import TimetrackCore

/// The app's global shortcuts and whether macOS uses them itself, for the views that show or record them.
@MainActor @Observable
final class GlobalShortcuts {
    static let shared = GlobalShortcuts()

    private var shortcuts: [KeyboardShortcuts.Name: KeyboardShortcuts.Shortcut] = [:]
    private var conflicts: [KeyboardShortcuts.Name: SystemShortcuts.Conflict] = [:]
    /// The shortcut that `--shortcut-conflict` pretends macOS uses: the one at launch, so that recording another ends the conflict.
    private let simulated = LaunchOptions.shortcutConflict == nil ? nil : KeyboardShortcuts.getShortcut(for: .openInputLine)

    private init() {
        refresh()
        // The user may come back from System Settings, or have added an input source meanwhile.
        for name in [NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    func shortcut(for name: KeyboardShortcuts.Name) -> KeyboardShortcuts.Shortcut? { shortcuts[name] }

    /// Explains why the shortcut may not work and what to do; `nil` without a conflict.
    func notice(for name: KeyboardShortcuts.Name) -> String? {
        guard let conflict = conflicts[name], let shortcut = shortcuts[name]?.description else { return nil }
        return switch conflict {
        case .inputSource:
            String(localized: "macOS also uses \(shortcut) to switch the input source, so it may not reach Timetrack. Record another shortcut, or turn off the one of macOS in System Settings under Keyboard › Keyboard Shortcuts › Input Sources.",
                   comment: "Notice below a shortcut recorder")
        case .other:
            String(localized: "macOS also uses \(shortcut) itself, so it may not reach Timetrack. Record another shortcut, or turn off the one of macOS in System Settings under Keyboard › Keyboard Shortcuts.",
                   comment: "Notice below a shortcut recorder")
        }
    }

    func refresh() {
        let system = SystemShortcuts.current
        shortcuts = [:]
        conflicts = [:]
        for name in [KeyboardShortcuts.Name.openInputLine, .stopTracking] {
            guard let shortcut = KeyboardShortcuts.getShortcut(for: name) else { continue }
            shortcuts[name] = shortcut
            conflicts[name] = shortcut == simulated ? LaunchOptions.shortcutConflict : system.conflict(with: KeyCombination(
                keyCode: shortcut.carbonKeyCode, modifiers: shortcut.carbonModifiers))
        }
    }
}

/// Records a global shortcut; `GlobalShortcuts` learns of the change.
struct ShortcutRecorder: View {
    let name: KeyboardShortcuts.Name

    var body: some View {
        KeyboardShortcuts.Recorder(for: name) { _ in GlobalShortcuts.shared.refresh() }
    }
}

extension SystemShortcuts {
    /// As set in System Settings right now.
    fileprivate static var current: SystemShortcuts {
        var list: Unmanaged<CFArray>?
        let hotKeys = CopySymbolicHotKeys(&list) == noErr ? list?.takeRetainedValue() as? [[String: Any]] : nil
        let enabled = (hotKeys ?? []).compactMap { hotKey -> KeyCombination? in
            guard hotKey[kHISymbolicHotKeyEnabled] as? Bool == true,
                  let keyCode = hotKey[kHISymbolicHotKeyCode] as? Int,
                  let modifiers = hotKey[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return KeyCombination(keyCode: keyCode, modifiers: modifiers)
        }
        // Keyboard layouts and input methods the user can switch to, without the emoji viewer and the like.
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
                      kTISPropertyInputSourceIsSelectCapable: true] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]
        return SystemShortcuts(enabled: Set(enabled), hasSeveralInputSources: (sources?.count ?? 0) > 1)
    }
}
