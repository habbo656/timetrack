import AppKit
import SwiftUI
import TimetrackCore

extension DiscardedTimeEntry {
    /// The hint naming the discarded Activity and its Project, if any.
    var hint: String {
        if let projectName {
            String(localized: "“\(activityDescription)” (\(projectName)) was not recorded: it lasted less than a minute.",
                   comment: "Hint after a Time Entry under a minute was discarded; Activity and Project")
        } else {
            String(localized: "“\(activityDescription)” was not recorded: it lasted less than a minute.",
                   comment: "Hint after a Time Entry under a minute was discarded; Activity without Project")
        }
    }
}

/// Briefly shows a hint as a floating, non-activating panel where the Input Line opens, above all apps,
/// full-screen ones included; it fades after a few seconds or on a click.
@MainActor
final class DiscardHintController {
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                            backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        return panel
    }()
    private var hideTask: Task<Void, Never>?

    @discardableResult
    func show(_ text: String, for duration: Duration = .seconds(4)) -> NSPanel {
        let hosting = NSHostingController(rootView: DiscardHintView(text: text) { [weak self] in self?.close() })
        hosting.sizingOptions = .preferredContentSize
        panel.contentViewController = hosting
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = hosting.view.fittingSize
            let top = visible.maxY - visible.height * 0.2
            panel.setFrame(NSRect(x: visible.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height),
                           display: true)
        }
        panel.orderFrontRegardless()
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.close()
        }
        return panel
    }

    /// The panel while it shows a hint.
    var visiblePanel: NSPanel? { panel.isVisible ? panel : nil }

    func close() {
        hideTask?.cancel()
        hideTask = nil
        panel.orderOut(nil)
        panel.contentViewController = nil
    }
}

private struct DiscardHintView: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .fixedSize()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
    }
}
