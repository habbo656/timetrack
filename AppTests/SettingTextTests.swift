import AppKit
import SwiftUI
import Testing
@testable import TimetrackCore

/// The Summary Prompt and the Export Template while they are edited in Settings.
/// One after the other, since only one window at a time can have the name of the Settings.
@MainActor
@Suite(.serialized)
struct SettingTextTests {
    let app: TestApp
    var store: AppStore { app.store }

    init() throws { app = try TestApp() }

    @Test func aTextIsStoredOnlyWhenTheEditorIsLeft() {
        let prompt = app.book.summaryPrompt
        store.summaryPrompt.text = "Be brief"
        #expect(app.book.summaryPrompt == prompt)
        #expect(store.summaryPrompt.commit())
        #expect(app.book.summaryPrompt == "Be brief")
        store.exportTemplate.text = "{{#days}}{{date}}{{/days}}"
        #expect(store.exportTemplate.commit())
        #expect(app.book.exportTemplate == "{{#days}}{{date}}{{/days}}")
        #expect(app.failures.isEmpty)
    }

    @Test func aTextThatCannotBeStoredStaysUntilTheUserDecides() {
        let prompt = app.book.summaryPrompt
        store.summaryPrompt.text = "Be brief"
        app.whileSavingFails { #expect(!store.summaryPrompt.commit()) }
        #expect(store.summaryPrompt.text == "Be brief")
        #expect(store.summaryPrompt.hasFailed)
        #expect(app.failures.count == 1)
        #expect(app.book.summaryPrompt == prompt)
        #expect(store.summaryPrompt.commit())
        #expect(!store.summaryPrompt.hasFailed)
        #expect(app.book.summaryPrompt == "Be brief")

        store.summaryPrompt.text = "Be very brief"
        app.whileSavingFails { #expect(!store.summaryPrompt.commit()) }
        store.summaryPrompt.discard()
        #expect(store.summaryPrompt.text == "Be brief")
        #expect(!store.summaryPrompt.hasFailed)
    }

    @Test func theDefaultTemplateFollowsTheLanguageButNotATypedOne() {
        store.summaryLanguage = .german
        #expect(store.exportTemplate.text == ProjectBook.defaultExportTemplate(.german))
        #expect(!store.exportTemplate.isChanged)
        store.exportTemplate.text = "Mine"
        store.summaryLanguage = .english
        #expect(store.exportTemplate.text == "Mine")
        store.exportTemplate.discard()
        #expect(store.exportTemplate.text == ProjectBook.defaultExportTemplate(.english))
    }

    // MARK: In the editor, without showing its window

    /// The Settings' window with the editor of the Summary Prompt, in which "Be brief" was typed.
    private func windowWithTypedText() async throws -> NSWindow {
        let row = LongTextRow("Summary Prompt", text: store.summaryPrompt, default: ProjectBook.defaultSummaryPrompt)
        let window = NSWindow(contentViewController: NSHostingController(rootView: row))
        window.isReleasedWhenClosed = false
        #expect(window.setFrameAutosaveName(SettingsView.windowName))
        window.layoutIfNeeded()
        func textView(in view: NSView?) -> NSTextView? {
            (view as? NSTextView) ?? view?.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        let editor = try #require(textView(in: window.contentView))
        #expect(window.makeFirstResponder(editor))
        try await Task.sleep(for: .milliseconds(100))
        editor.selectAll(nil)
        editor.insertText("Be brief", replacementRange: editor.selectedRange())
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.summaryPrompt.text == "Be brief")
        #expect(app.book.summaryPrompt != "Be brief")
        return window
    }

    @Test func leavingTheEditorStoresTheText() async throws {
        let window = try await windowWithTypedText()
        defer { window.setFrameAutosaveName("") }
        window.makeFirstResponder(nil)
        #expect(await waitUntil { app.book.summaryPrompt == "Be brief" })
    }

    @Test func closingTheSettingsStoresTheText() async throws {
        let window = try await windowWithTypedText()
        defer { window.setFrameAutosaveName("") }
        window.close()
        #expect(await waitUntil { app.book.summaryPrompt == "Be brief" })
    }

    @Test func anotherWindowStoresTheTextButTheSettingsThemselvesDoNot() async throws {
        let window = try await windowWithTypedText()
        defer { window.setFrameAutosaveName("") }
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        #expect(app.book.summaryPrompt != "Be brief")
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: NSWindow())
        #expect(await waitUntil { app.book.summaryPrompt == "Be brief" })
    }
}
