import AppKit
import KeyboardShortcuts
import SwiftUI

/// Owns the menu bar status item. An `NSStatusItem` (rather than SwiftUI's `MenuBarExtra`) is used
/// because the spec needs a tooltip on the icon. The menu is rebuilt each time it opens.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    /// The actions, provided by the app delegate.
    struct Actions {
        var status: () -> MenuBarStatus
        var display: () -> AppSettings.MenuBarDisplay
        var stopTracking: () -> Void
        /// `nil` removes the booking.
        var book: (_ until: Date?) -> Void
        var openInputLine: () -> Void
        var openReport: () -> Void
        var openProjects: () -> Void
        var openSettings: () -> Void
    }

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let actions: Actions
    private let menu = NSMenu()

    init(actions: Actions) {
        self.actions = actions
        super.init()
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        menu.delegate = self
        statusItem.menu = menu
        refresh()
        // Keeps the running duration and today's total current while the clock runs.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                self?.refresh()
            }
        }
    }

    func refresh() {
        let status = actions.status()
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: status.symbolName, accessibilityDescription: String(localized: "Timetrack"))
        button.title = status.buttonTitle(actions.display())
        button.toolTip = status.tooltip
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu, status: actions.status())
    }

    private func rebuild(_ menu: NSMenu, status: MenuBarStatus) {
        menu.removeAllItems()

        let header = NSMenuItem()
        let hosting = NSHostingView(rootView: MenuBarHeader(status: status))
        hosting.frame.size = hosting.fittingSize
        header.view = hosting
        menu.addItem(header)
        menu.addItem(.separator())

        let stop = item(String(localized: "Stop Tracking"), #selector(stopTracking), key: ".")
        if !status.isTracking { stop.action = nil } // disabled while idle
        menu.addItem(stop)
        menu.addItem(bookingItem(status))
        let inputLine = item(String(localized: "Open Input Line…"), #selector(openInputLine))
        inputLine.setShortcut(for: .openInputLine)
        menu.addItem(inputLine)
        menu.addItem(item(String(localized: "Open Report…"), #selector(openReport), key: "r"))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Manage Projects…"), #selector(openProjects)))
        menu.addItem(item(String(localized: "Settings…"), #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Timetrack"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    /// "Book Until" with the times offered; disabled while idle.
    private func bookingItem(_ status: MenuBarStatus) -> NSMenuItem {
        let bookUntil = NSMenuItem(title: String(localized: "Book Until", comment: "Menu with times until which nothing stops tracking by itself"),
                                   action: nil, keyEquivalent: "")
        guard let running = status.running else { return bookUntil }
        let submenu = NSMenu()
        for time in status.bookingTimes {
            let choice = item(Format.time(time), #selector(book))
            choice.representedObject = time
            choice.state = time == running.bookedUntil ? .on : .off
            submenu.addItem(choice)
        }
        if running.bookedUntil != nil {
            submenu.addItem(.separator())
            submenu.addItem(item(String(localized: "Remove Booking"), #selector(book)))
        }
        bookUntil.submenu = submenu
        return bookUntil
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func stopTracking() {
        actions.stopTracking()
        refresh()
    }

    @objc private func book(_ sender: NSMenuItem) {
        actions.book(sender.representedObject as? Date)
        refresh()
    }

    @objc private func openInputLine() {
        actions.openInputLine()
    }

    @objc private func openReport() {
        actions.openReport()
    }

    @objc private func openProjects() {
        actions.openProjects()
    }

    @objc private func openSettings() {
        actions.openSettings()
    }

    // MARK: Debug

    /// Plain-text rendering of icon, title, tooltip and menu, for `--describe-menubar`.
    func describe() -> String {
        let status = actions.status()
        rebuild(menu, status: status)
        var lines = [
            "icon: \(status.symbolName)",
            "title: \(statusItem.button?.title ?? "")",
            "tooltip: \(status.tooltip.replacingOccurrences(of: "\n", with: " | "))",
            "menu:",
        ]
        func walk(_ menu: NSMenu, indent: String) {
            for item in menu.items {
                if item.isSeparatorItem { lines.append("\(indent)---"); continue }
                if item.view != nil { lines.append("\(indent)[header]"); continue }
                let mark = item.state == .on ? "✓ " : ""
                let flags = [item.action == nil && item.submenu == nil && !item.isSectionHeader ? "disabled" : nil,
                             item.keyEquivalent.isEmpty ? nil : Self.shortcut(item)].compactMap { $0 }
                lines.append("\(indent)\(mark)\(item.title)\(flags.isEmpty ? "" : " (\(flags.joined(separator: ", ")))")")
                if let submenu = item.submenu { walk(submenu, indent: indent + "  ") }
            }
        }
        walk(menu, indent: "  ")
        return lines.joined(separator: "\n")
    }

    /// "⌘R", "⌃⌥Space".
    private static func shortcut(_ item: NSMenuItem) -> String {
        let flags = item.keyEquivalentModifierMask
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let key = item.keyEquivalent == " " ? "Space" : item.keyEquivalent.uppercased()
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + key
    }
}
