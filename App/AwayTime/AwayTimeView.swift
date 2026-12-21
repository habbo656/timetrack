import SwiftUI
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
                RadioRow(.lastActivity, selection: $model.choice) {
                    HStack(spacing: 6) {
                        Text("Last Activity:")
                        if let last = model.lastActivity { ActivityLabel(activity: last, data: model.data) }
                    }
                }
                RadioRow(.newActivity, selection: $model.choice) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("New Activity:")
                            TextField("Description @Project", text: $model.newActivityText)
                                .textFieldStyle(.roundedBorder)
                                .disabled(model.choice != .newActivity)
                        }
                        if let notice = model.newActivityNotice {
                            Label { Text(verbatim: notice) } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            .font(.callout)
                        }
                    }
                }
                RadioRow(.existingActivity, selection: $model.choice) {
                    HStack {
                        Text("Existing Activity:")
                        Picker(selection: $model.existingActivityID) {
                            ForEach(model.existingActivities) { activity in
                                Text(verbatim: "\(activity.description) (\(Format.projectName(model.data.project(activity.projectID))))")
                                    .tag(Optional(activity.id))
                            }
                        } label: {
                            EmptyView()
                        }
                        .labelsHidden()
                        .disabled(model.choice != .existingActivity)
                    }
                }
                RadioRow(.discard, selection: $model.choice) {
                    Text("Discard")
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Afterwards").fontWeight(.semibold)
                RadioRow(true, selection: $model.keepsTracking) {
                    if let next = model.nextActivityDescription {
                        Text("Keep tracking “\(next)”")
                    } else {
                        Text("Keep tracking")
                    }
                }
                RadioRow(false, selection: $model.keepsTracking) {
                    Text("Stop tracking")
                }
            }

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

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 28))
                .foregroundStyle(.indigo)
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
    let activity: MockActivity
    let data: MockDataSet

    var body: some View {
        let project = data.project(activity.projectID)
        HStack(spacing: 5) {
            Text(verbatim: activity.description).fontWeight(.medium)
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
    @ViewBuilder let content: Content

    init(_ value: Value, selection: Binding<Value>, @ViewBuilder content: () -> Content) {
        self.value = value
        _selection = selection
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: selection == value ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(selection == value ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityAddTraits(selection == value ? [.isButton, .isSelected] : .isButton)
            content
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { selection = value })
    }
}
