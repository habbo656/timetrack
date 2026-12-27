import SwiftUI
import TimetrackCore
import TimetrackMockData

/// Asks what to do with the Away Time: assign it (last, new or chosen Activity) or discard it,
/// then keep tracking or stop.
struct AwayTimeView: View {
    @Bindable var model: AwayTimeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Assign the Away Time to").fontWeight(.semibold)
                row(.lastActivity, name: "\(String(localized: "Last Activity:")) \(ActivityLabel.text(model.lastActivity, data: model.data))") {
                    HStack(spacing: 6) {
                        Text("Last Activity:")
                        ActivityLabel(activity: model.lastActivity, data: model.data)
                    }
                    .accessibilityHidden(true)
                }
                row(.newActivity, name: String(localized: "New Activity:")) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("New Activity:").accessibilityHidden(true)
                            ProjectTextField(text: $model.newActivityText, data: model.data, completion: model.completion)
                                .disabled(model.choice != .newActivity)
                                .accessibilityLabel("New Activity:")
                        }
                        if let notice = model.newActivityNotice {
                            NoticeLabel(text: notice)
                        }
                    }
                }
                row(.existingActivity, name: String(localized: "Existing Activity:")) {
                    HStack {
                        Text("Existing Activity:").accessibilityHidden(true)
                        PopUpButton(name: String(localized: "Existing Activity:"),
                                    items: model.existingActivities.map { ($0.id, "\($0.descriptionText) (\(Format.projectName(model.data.project($0.project?.id))))") },
                                    selection: $model.existingActivityID)
                            .disabled(model.choice != .existingActivity)
                    }
                }
                row(.discard, name: String(localized: "Discard")) {
                    Text("Discard").accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Assign the Away Time to")

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Afterwards").fontWeight(.semibold)
                afterwardsRow(true, name: model.nextActivityDescription.map { String(localized: "Keep tracking “\($0)”") }
                    ?? String(localized: "Keep tracking"))
                afterwardsRow(false, name: String(localized: "Stop tracking"))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Afterwards")

            HStack {
                Spacer()
                Button("Apply") { model.apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.assignment == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The chosen one has the keyboard focus when the dialog opens.
    private func row(_ choice: AwayTimeModel.Choice, name: String, @ViewBuilder content: () -> some View) -> some View {
        RadioRow(choice, selection: $model.choice, group: "assignment", name: name, focusesOnAppear: choice == model.choice, content: content)
    }

    private func afterwardsRow(_ keepsTracking: Bool, name: String) -> some View {
        RadioRow(keepsTracking, selection: $model.keepsTracking, group: "afterwards", name: name) {
            Text(verbatim: name).accessibilityHidden(true)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 28))
                .foregroundStyle(.indigo)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome back").font(.title2).fontWeight(.semibold)
                Text("You were away from \(Format.time(model.awayTime.start)) to \(Format.time(model.awayTime.end)) (\(Format.duration(minutes: model.awayTime.minutes))).")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// An Activity's description with its Project colour and name.
private struct ActivityLabel: View {
    let activity: Activity
    let data: MockDataSet

    /// As VoiceOver reads it.
    static func text(_ activity: Activity, data: MockDataSet) -> String {
        "\(activity.descriptionText), \(Format.projectName(data.project(activity.project?.id)))"
    }

    var body: some View {
        let project = data.project(activity.project?.id)
        HStack(spacing: 5) {
            Text(verbatim: activity.descriptionText).fontWeight(.medium)
            Circle().fill(Color.project(project)).frame(width: 8, height: 8)
            Text(verbatim: Format.projectName(project)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}

/// A radio button whose label may hold controls of its own (a text field, a popup).
private struct RadioRow<Value: Hashable, Content: View>: View {
    let value: Value
    @Binding var selection: Value
    let group: String
    let name: String
    let focusesOnAppear: Bool
    let content: Content

    /// `name` is what VoiceOver reads; text in the label that repeats it is hidden from VoiceOver.
    init(_ value: Value, selection: Binding<Value>, group: String, name: String, focusesOnAppear: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.value = value
        _selection = selection
        self.group = group
        self.name = name
        self.focusesOnAppear = focusesOnAppear
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            RadioButton(name: name, group: group, isOn: selection == value, focusesOnAppear: focusesOnAppear) { selection = value }
                .fixedSize()
            content
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { selection = value })
    }
}
