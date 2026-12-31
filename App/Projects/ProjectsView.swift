import SwiftUI
import TimetrackCore

/// Project management: the list on the left, the selected or new Project's form on the right.
struct ProjectsView: View {
    @Bindable var model: ProjectsModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $model.selection) {
                    Section("Projects") { rows(archived: false) }
                    if model.store.data.projects.contains(where: \.isArchived) {
                        Section("Archived") { rows(archived: true) }
                    }
                    if model.selection == .new || model.shown == .new {
                        Section {
                            Text("New Project").italic().tag(ProjectsModel.Selection.new)
                        }
                    }
                }
                Divider()
                HStack {
                    Button("New Project", systemImage: "plus") { model.selection = .new }
                        .buttonStyle(.borderless)
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 240)
            Divider()
            Group {
                if let form = model.form, !form.isDeleted {
                    ProjectForm(form: form) { model.save() }.id(ObjectIdentifier(form))
                } else {
                    placeholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 680, height: 420)
    }

    private var placeholder: some View {
        Text("Select a Project").foregroundStyle(.secondary)
    }

    private func rows(archived: Bool) -> some View {
        ForEach(model.projects(archived: archived)) { project in
            HStack(spacing: 8) {
                Circle().fill(Color.project(project)).frame(width: 10, height: 10)
                Text(verbatim: Format.projectName(project)).lineLimit(1)
            }
            .foregroundStyle(archived ? .secondary : .primary)
            .tag(ProjectsModel.Selection.project(project.id))
        }
    }
}

/// Edits a Project's name, description and colour, applied with Save; archiving and deleting act at once.
private struct ProjectForm: View {
    @Bindable var form: ProjectFormModel
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 12) {
                GridRow {
                    label("Name")
                    TextField("Single word, typed as @Name", text: $form.name).textFieldStyle(.roundedBorder).accessibilityLabel("Name")
                }
                // An empty name only disables the button.
                if let nameError = form.nameError, nameError != .emptyName {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        NoticeLabel(text: nameError.notice)
                    }
                }
                GridRow {
                    label("Description")
                    TextField("Optional, e.g. the full name", text: $form.description).textFieldStyle(.roundedBorder).accessibilityLabel("Description")
                }
                GridRow {
                    label("Colour")
                    colorChoice
                }
            }
            HStack {
                Spacer()
                Button(form.project == nil ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(form.nameError != nil || (form.project != nil && !form.hasUnsavedChanges))
            }
            if let commandNotice = form.commandNotice {
                NoticeLabel(text: commandNotice)
            }
            if let project = form.project {
                Divider()
                lifecycle(of: project)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private var colorChoice: some View {
        HStack(spacing: 8) {
            ForEach(Array(zip(ProjectPalette.colors, ProjectPalette.names)), id: \.0) { hex, name in
                Button { form.colorHex = hex } label: {
                    Circle().fill(Color(hex: hex)).frame(width: 18, height: 18)
                        .padding(3)
                        .overlay { if hex == form.colorHex { Circle().strokeBorder(.primary, lineWidth: 1.5) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(name))
                .accessibilityAddTraits(hex == form.colorHex ? .isSelected : [])
            }
            ColorPicker(selection: Binding(get: { Color(hex: form.colorHex) }, set: { form.colorHex = $0.hex }), supportsOpacity: false) {
                EmptyView()
            }
            .labelsHidden()
            .help("Other colour")
            .accessibilityLabel("Other colour")
        }
    }

    @ViewBuilder private func lifecycle(of project: ProjectValue) -> some View {
        let hasTimeEntries = form.store.hasTimeEntries(projectID: project.id)
        VStack(alignment: .leading, spacing: 6) {
            Button(project.isArchived ? "Unarchive" : "Archive") {
                form.perform { try form.store.setProject(project.id, archived: !project.isArchived) }
            }
            caption("Archived Projects are not offered in the Input Line but stay in Reports.")
        }
        VStack(alignment: .leading, spacing: 6) {
            Button("Delete", role: .destructive) { form.perform { try form.store.deleteProject(project.id) } }
                .disabled(hasTimeEntries)
            if hasTimeEntries {
                caption("This Project has Time Entries and cannot be deleted. Archive it instead.")
            }
        }
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// The colours offered for Projects.
enum ProjectPalette {
    static let colors = ["#3B82F6", "#10B981", "#F59E0B", "#8B5CF6", "#EF4444", "#EC4899", "#14B8A6", "#84CC16"]
    /// What VoiceOver reads for `colors`, in the same order.
    static let names: [LocalizedStringResource] = ["Blue", "Green", "Amber", "Violet", "Red", "Pink", "Teal", "Lime"]

    /// The first colour no Project has yet.
    static func next(in projects: [ProjectValue]) -> String {
        let used = Set(projects.map(\.colorHex))
        return colors.first { !used.contains($0) } ?? colors[0]
    }
}

extension ProjectError {
    var notice: String {
        switch self {
        case .emptyName: String(localized: "Type a name.", comment: "Project name notice")
        case .nameContainsWhitespace: String(localized: "The name must be a single word.", comment: "Project name notice")
        case .nameTaken: String(localized: "Another Project already has this name.", comment: "Project name notice")
        case .hasTimeEntries: String(localized: "This Project has Time Entries and cannot be deleted.", comment: "Project notice")
        case .missing: String(localized: "This Project no longer exists.", comment: "Project notice")
        }
    }
}
