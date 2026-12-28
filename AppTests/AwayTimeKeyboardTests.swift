import AppKit
import SwiftUI
import Testing
@testable import TimetrackCore

/// The keyboard in the Away Time dialog, without Tab and the Space bar, which work only in the key window of the active app.
@MainActor
struct AwayTimeKeyboardTests {
    let app: TestApp
    let model: AwayTimeModel
    let window: NSWindow

    init() throws {
        app = try TestApp()
        let app = app
        app.store.handleSystemEvent { book in
            app.clock.now = TestApp.at(14, 30)
            book.screenLocked()
            app.clock.now = LaunchOptions.now
            book.screenUnlocked()
        }
        model = AwayTimeModel(store: app.store, awayTime: try #require(app.book.pendingAwayTime), choice: .lastActivity,
                              newActivityText: "") { _, _ in }
        window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: AwayTimeView(model: model))
        window.layoutIfNeeded()
    }

    /// Top to bottom.
    private var radioButtons: [NSButton] {
        func buttons(in view: NSView) -> [NSButton] {
            view.subviews.flatMap { subview in
                if let button = subview as? NSButton, !(button is NSPopUpButton), button.accessibilityLabel()?.isEmpty == false { return [button] }
                return buttons(in: subview)
            }
        }
        return window.contentView.map(buttons)?.sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY } ?? []
    }

    private func press(_ character: String, keyCode: UInt16) throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(try #require(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode)))
        }
        window.layoutIfNeeded()
    }

    @Test func tabStopsAtEveryRadioButton() {
        #expect(radioButtons.map { $0.accessibilityLabel() } == [
            "Last Activity: Fix login, Acme · Acme Portal", "New Activity:", "Existing Activity:", "Discard",
            "Keep tracking “Fix login”", "Stop tracking",
        ])
        #expect(radioButtons.map(\.state) == [.on, .off, .off, .off, .on, .off])
        #expect(radioButtons.allSatisfy { $0.canBecomeKeyView })
    }

    @Test func theFocusAloneChoosesNothing() throws {
        let existing = try #require(radioButtons.dropFirst(2).first)
        #expect(window.makeFirstResponder(existing))
        #expect(model.choice == .lastActivity)
        // What the Space bar does.
        existing.performClick(nil)
        #expect(model.choice == .existingActivity)
    }

    @Test func theArrowKeysChooseTheNeighbourInTheGroup() throws {
        let buttons = radioButtons
        try #require(buttons.count == 6)
        window.makeFirstResponder(buttons[2])
        try press("\u{F701}", keyCode: 125)
        #expect(model.choice == .discard)
        #expect(window.firstResponder === buttons[3])
        // Not on to the other group.
        try press("\u{F701}", keyCode: 125)
        #expect(window.firstResponder === buttons[3])
        #expect(model.keepsTracking)
        try press("\u{F700}", keyCode: 126)
        #expect(model.choice == .existingActivity)
    }
}
