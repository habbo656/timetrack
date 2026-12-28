import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackCore

/// The introduction for new users (#81): sets up the first Projects and starts the first Activity in four steps.
struct IntroductionView: View {
    let model: IntroductionModel
    /// The Project name being typed. Kept here, so that Return creates the Project before it leads to the next step.
    @State private var projectName = ""

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.step {
                case .welcome: WelcomeStep()
                case .projects: ProjectsStep(model: model, name: $projectName)
                case .start: StartStep(model: model)
                case .tips: TipsStep(model: model)
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Divider()
            footer
        }
        .frame(width: 640, height: 530)
        .onChange(of: model.step) { projectName = "" }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 8) {
                ForEach(IntroductionModel.Step.allCases, id: \.self) { step in
                    Circle().fill(step == model.step ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            HStack {
                if model.isFirst {
                    Button("Skip Introduction") { model.skip() }.buttonStyle(.link)
                } else {
                    Button("Back") { model.back() }
                }
                Spacer()
                Button(model.isLast ? "Done" : "Continue") { model.next() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(projectName.isEmpty ? .defaultAction : nil)
            }
        }
        .controlSize(.large)
        .padding(16)
    }
}

/// A step's title and the sentence below it.
private struct StepHeader: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.title.bold())
            Text(text)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Welcome

private struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            StepHeader(title: "Welcome to Timetrack",
                       text: "Type what you are working on. Timetrack tells you at the end of the day how long each Project took.")
            VStack(alignment: .leading, spacing: 16) {
                fact("menubar.arrow.up.rectangle", "Lives in the menu bar",
                     "Look for this icon at the top right: \(Image(systemName: "pause.circle")). While tracking, it turns into \(Image(systemName: "record.circle.fill")).")
                fact("lock", "Stays on your Mac", "No account, no cloud. Everything you enter stays on this Mac.")
            }
            .padding(.top, 8)
        }
    }

    private func fact(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.tint).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Projects

private struct ProjectsStep: View {
    let model: IntroductionModel
    @Binding var name: String
    @State private var notice: String?
    @FocusState private var isFocused: Bool

    private var nameError: ProjectError? { model.store.projectNameError(name, for: nil) }

    var body: some View {
        VStack(spacing: 20) {
            StepHeader(title: "What do you work for?",
                       text: "Create your first Projects, such as customers or products. You can add more at any time, or do without.")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Single word, e.g. Acme", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .focused($isFocused)
                    Button("Add", action: add)
                        .keyboardShortcut(name.isEmpty ? nil : .defaultAction)
                        .disabled(nameError != nil)
                }
                .controlSize(.large)
                if let text = !name.isEmpty ? nameError?.notice : notice {
                    NoticeLabel(text: text)
                }
                if !model.projects.isEmpty {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(model.projects) { row($0) }
                        }
                    }
                    .frame(maxHeight: 200)
                }
            }
            .frame(width: 360)
        }
        .onAppear { isFocused = true }
    }

    private func row(_ project: ProjectValue) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color.project(project)).frame(width: 10, height: 10)
            Text(verbatim: Format.projectName(project)).lineLimit(1)
            Spacer()
            if model.canRemove(project) {
                Button("Remove", systemImage: "xmark.circle.fill") { perform { try model.remove(project) } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove")
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    private func add() {
        perform {
            try model.createProject(named: name)
            name = ""
        }
        isFocused = true
    }

    private func perform(_ command: () throws -> Void) {
        do {
            try command()
            notice = nil
        } catch {
            notice = (error as? ProjectError)?.notice ?? String(localized: "The change could not be saved.", comment: "Project notice")
        }
    }
}

// MARK: Start

private struct StartStep: View {
    let model: IntroductionModel
    private let shortcuts = GlobalShortcuts.shared

    var body: some View {
        VStack(spacing: 20) {
            StepHeader(title: "Start your first Activity",
                       text: "The Input Line opens in any app. Try it now with what you are really working on.")
            if let activity = model.runningActivity {
                running(activity)
            } else {
                instructions
            }
        }
    }

    private var instructions: some View {
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 16) {
                step(1) {
                    if let shortcut = shortcuts.shortcut(for: .openInputLine) {
                        Text("Press")
                        KeyCaps(text: shortcut.description)
                        Text("or").foregroundStyle(.secondary)
                    }
                    Button("Open Input Line") { model.openInputLine() }
                }
                step(2) {
                    Text("Type, for example:")
                    Text(verbatim: example)
                        .font(.body.monospaced())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                }
                step(3) {
                    Text("Confirm with")
                    KeyCaps(text: "↩")
                }
            }
            Text("To stop, type “stop” in the Input Line. To switch, start the next Activity.")
                .foregroundStyle(.secondary)
            Divider().frame(width: 360)
            VStack(spacing: 10) {
                if let notice = shortcuts.notice(for: .openInputLine) {
                    NoticeLabel(text: notice).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text("Prefer another shortcut?").foregroundStyle(.secondary)
                    ShortcutRecorder(name: .openInputLine)
                }
            }
        }
    }

    private func running(_ activity: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(.green)
            Text("It is running!").font(.title2.bold())
            HStack(spacing: 8) {
                Image(systemName: "record.circle.fill").foregroundStyle(.red)
                Text(verbatim: activity).fontWeight(.medium).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.5), in: Capsule())
            Text("To stop, type “stop” in the Input Line. To switch, start the next Activity.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 12)
    }

    /// With the user's own Project, so that typing it as shown works.
    private var example: String {
        let activity = String(localized: "Prepare meeting", comment: "Example of an Activity in the introduction")
        return [activity, model.projects.first.map { "@\($0.name)" }].compactMap { $0 }.joined(separator: " ")
    }

    private func step(_ number: Int, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: "\(number)")
                .font(.callout.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(.tint, in: Circle())
                .padding(.trailing, 4)
            content()
        }
        .frame(minHeight: 28)
    }
}

/// A shortcut drawn as a key.
private struct KeyCaps: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.background, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }
}

// MARK: Tips

private struct TipsStep: View {
    let model: IntroductionModel

    var body: some View {
        VStack(spacing: 22) {
            StepHeader(title: "Good to know", text: "Timetrack does the rest while you work.")
            HStack(alignment: .top, spacing: 14) {
                card("Away? No problem", "Tracking stops when you leave your Mac. When you return, you decide what the time was.") {
                    AwayPicture()
                }
                card("Your Report", "See your Day, Week or Month and correct entries as in a calendar.") {
                    ReportPicture()
                }
                card("Summaries", "Your Activities become bullet points per Project, ready to copy into your timesheet.") {
                    SummaryPicture()
                }
            }
            questions
        }
    }

    private func card(_ title: LocalizedStringKey, _ text: LocalizedStringKey, @ViewBuilder picture: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            picture()
                .frame(maxWidth: .infinity)
                .frame(height: 92)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
                .padding(.bottom, 4)
            Text(title).fontWeight(.semibold)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var questions: some View {
        VStack(spacing: 10) {
            question("bell.badge", "Forgot to start?", model.notifications == .denied
                ? "Notifications are off. You can allow them in System Settings under Notifications."
                : "Timetrack can remind you when you work and nothing is tracked. It sends no other notifications.") {
                switch model.notifications {
                case .notAsked: Button("Allow Notifications") { model.askForNotifications() }
                case .allowed: Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .denied: EmptyView()
                }
            }
            Divider()
            question("power", "Launch at login?", needsApproval
                ? "Allow Timetrack under Login Items in System Settings to launch it at login."
                : "Timetrack is then always ready, and no working time is missed. You can change this in Settings.") {
                Toggle("Launch at login", isOn: Bindable(model.store).settings.launchesAtLogin)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
    }

    private var needsApproval: Bool {
        model.store.settings.launchesAtLogin && !LaunchOptions.usesIsolatedStore && LoginItem.needsApproval
    }

    private func question(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey,
                          @ViewBuilder answer: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(.tint).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            answer()
        }
    }
}

/// Tracked time, a gap with a question mark, tracked time.
private struct AwayPicture: View {
    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 5).fill(.blue.gradient).frame(width: 44)
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .frame(width: 40)
                .overlay { Image(systemName: "questionmark").font(.title3.bold()).foregroundStyle(.secondary) }
            RoundedRectangle(cornerRadius: 5).fill(.blue.gradient).frame(width: 28)
        }
        .frame(height: 36)
    }
}

/// Blocks in the columns of a Week.
private struct ReportPicture: View {
    private static let columns: [[(Color, CGFloat)]] = [
        [(.blue, 24), (.orange, 34)], [(.green, 40), (.blue, 16)], [(.blue, 14), (.purple, 22), (.green, 16)],
        [(.orange, 48)], [(.blue, 30), (.green, 20)],
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            ForEach(Self.columns.indices, id: \.self) { column in
                VStack(spacing: 3) {
                    ForEach(Self.columns[column].indices, id: \.self) { block in
                        let (color, height) = Self.columns[column][block]
                        RoundedRectangle(cornerRadius: 3).fill(color.gradient).frame(width: 20, height: height)
                    }
                }
            }
        }
    }
}

/// A Project's name and its bullet points.
private struct SummaryPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(.blue).frame(width: 9, height: 9)
                Capsule().fill(.primary.opacity(0.6)).frame(width: 44, height: 7)
            }
            ForEach([84, 64, 74], id: \.self) { (width: CGFloat) in
                HStack(spacing: 6) {
                    Circle().fill(.secondary).frame(width: 4, height: 4)
                    Capsule().fill(.secondary.opacity(0.5)).frame(width: width, height: 5)
                }
                .padding(.leading, 3)
            }
        }
    }
}
