import AppKit
import SwiftUI
import TimetrackCore

/// The Spotlight-like input line: a large text field, an inline notice and the suggestion rows.
struct InputLineView: View {
    @Bindable var model: InputLineModel

    var body: some View {
        VStack(spacing: 0) {
            if let question = model.question {
                HStack(spacing: 8) {
                    Text("What was the meeting about?").fontWeight(.semibold)
                    Text(verbatim: question.details(position: model.questionPosition.position, count: model.questionPosition.count)).monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Button("Later") { model.cancel() }
                        .buttonStyle(.link)
                        .help("Keeps “\(MeetingQuestion.placeholder)” without a Project (Esc). You can change it in the Report.")
                }
                .font(.system(size: 13))
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 20))
                    .foregroundStyle(model.question != nil ? AnyShapeStyle(.indigo) : model.isTracking ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    // The field's placeholder tells the same.
                    .accessibilityHidden(true)
                InputField(model: model)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if let notice = model.notice {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(verbatim: notice)
                    Spacer()
                }
                .font(.system(size: 13))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            let rows = model.rows
            if !rows.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.isCompleting ? "Projects" : "Activities")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        InputLineRow(row: row, isSelected: index == model.selection) { model.choose(row) }
                    }
                }
                .padding(6)
                .onChange(of: model.selection.flatMap { rows.indices.contains($0) ? rows[$0].id : nil }, initial: true) {
                    if let selection = model.selection, rows.indices.contains(selection) { VoiceOver.announce(rows[selection].spokenText) }
                }
            }
        }
        .frame(width: 640)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator, lineWidth: 0.5))
    }

    private var symbol: String {
        if model.question != nil { return "video.fill" }
        return model.isTracking ? "record.circle.fill" : "pause.circle"
    }
}

/// Also a row of the `ProjectTextField` list. The keyboard focus stays in the text field, so whoever moves the selection
/// announces it.
struct InputLineRow: View {
    let row: InputLineModel.Row
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) { label }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: row.spokenText))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var label: some View {
        HStack(spacing: 8) {
            switch row {
            case let .activity(suggestion), let .interrupted(suggestion):
                dot(suggestion.project)
                if case .interrupted = row {
                    Text(verbatim: InputLineModel.Row.partOf(suggestion)).lineLimit(1)
                } else {
                    Text(verbatim: suggestion.description).lineLimit(1)
                }
                Spacer(minLength: 12)
                Text(verbatim: Format.projectName(suggestion.project))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            case let .event(event):
                Image(systemName: "calendar").frame(width: 9)
                Text(verbatim: event.title).lineLimit(1)
                Spacer(minLength: 12)
                Text(verbatim: [event.timeRange, event.project?.name].compactMap(\.self).joined(separator: " · "))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            case let .project(project):
                dot(project)
                Text(verbatim: "@\(project.name)").fontWeight(.medium)
                if let description = project.description {
                    Text(verbatim: description)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                }
                Spacer()
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }

    /// The Project's colour, ringed in white on the selection so it stays visible.
    private func dot(_ project: ProjectValue?) -> some View {
        Circle().fill(Color.project(project))
            .overlay { if isSelected { Circle().strokeBorder(.white, lineWidth: 1.5) } }
            .frame(width: 9, height: 9)
    }
}

/// An `NSTextField`, because a SwiftUI `TextField` lets the field editor consume the arrow keys
/// before they reach the suggestion list.
private struct InputField: NSViewRepresentable {
    let model: InputLineModel

    func makeNSView(context: Context) -> FocusingTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 22)
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = model.placeholder
        field.setAccessibilityLabel(model.question == nil ? String(localized: "Input Line") : String(localized: "What was the meeting about?"))
        field.stringValue = model.text
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: FocusingTextField, context: Context) {
        guard field.stringValue != model.text else { return }
        // Changed by the model, i.e. a completed `@Name`: put the cursor after it.
        field.stringValue = model.text
        field.currentEditor()?.selectedRange = NSRange(location: (model.text as NSString).length, length: 0)
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: InputLineModel

        init(model: InputLineModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            model.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): model.moveSelection(by: 1)
            case #selector(NSResponder.moveUp(_:)): 
                model.moveSelection(by: -1)
                // Back in the typed text.
                if model.selection == nil { VoiceOver.announce(model.text) }
            case #selector(NSResponder.insertNewline(_:)):
                model.confirm()
                // Refused.
                if let notice = model.notice { VoiceOver.announce(notice) }
            case #selector(NSResponder.insertTab(_:)): model.complete()
            case #selector(NSResponder.cancelOperation(_:)): model.cancel()
            default: return false
            }
            return true
        }
    }
}

/// Takes keyboard focus as soon as it is in a window.
private final class FocusingTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window?.makeFirstResponder(self) == true else { return }
        currentEditor()?.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
    }
}
