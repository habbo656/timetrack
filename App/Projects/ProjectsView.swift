import SwiftUI
import TimetrackCore
import TimetrackMockData

/// Project management: the list on the left, the selected or new Project's form on the right.
struct ProjectsView: View {
    let store: PrototypeStore

    enum Selection: Hashable {
        case project(MockProject.ID)
        case new
    }

    @State private var selection: Selection?

    init(store: PrototypeStore) {
        self.store = store
        _selection = State(initialValue: Self.launchSelection(in: store) ?? Self.projects(in: store, archived: false).first.map { .project($0.id) })
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    Section("Projects") { rows(archived: false) }
                    if store.data.projects.contains(where: \.isArchived) {
                        Section("Archived") { rows(archived: true) }
                    }
                    if selection == .new {
                        Section {
                            Text("New Project").italic().tag(Selection.new)
                        }
                    }
                }
                Divider()
                HStack {
                    Button("New Project", systemImage: "plus") { selection = .new }
                        .buttonStyle(.borderless)
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 240)
            Divider()
            Group {
                switch selection {
                case .new:
                    ProjectForm(store: store, project: nil) { selection = .project($0) }
                case let .project(id):
                    if let project = store.data.project(id) {
                        ProjectForm(store: store, project: project) { _ in }.id(id)
                    } else {
                        placeholder
                    }
                case nil:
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
        ForEach(Self.projects(in: store, archived: archived)) { project in
            HStack(spacing: 8) {
                Circle().fill(Color.project(project)).frame(width: 10, height: 10)
                Text(verbatim: Format.projectName(project)).lineLimit(1)
            }
            .foregroundStyle(archived ? .secondary : .primary)
            .tag(Selection.project(project.id))
        }
    }

    private static func projects(in store: PrototypeStore, archived: Bool) -> [MockProject] {
        store.data.projects
            .filter { $0.isArchived == archived }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// `--project new|<name>` pre-selects, for the `projects` snapshot.
    private static func launchSelection(in store: PrototypeStore) -> Selection? {
        guard let name = LaunchOptions.project else { return nil }
        return name == "new" ? .new : store.data.projects.first { $0.name == name }.map { .project($0.id) }
    }
}

/// Edits a Project's name, description and colour, applied with Save; archiving and deleting act at once.
private struct ProjectForm: View {
    let store: PrototypeStore
    /// `nil` creates a Project.
    let project: MockProject?
    /// Called with the saved Project's id.
    let didSave: (MockProject.ID) -> Void

    @State private var name: String
    @State private var description: String
    @State private var colorHex: String

    init(store: PrototypeStore, project: MockProject?, didSave: @escaping (MockProject.ID) -> Void) {
        self.store = store
        self.project = project
        self.didSave = didSave
        _name = State(initialValue: project?.name ?? "")
        _description = State(initialValue: project?.description ?? "")
        _colorHex = State(initialValue: project?.colorHex ?? ProjectPalette.next(in: store.data.projects))
    }

    private var nameError: ProjectError? { store.projectNameError(name, for: project?.id) }
    /// A refusal from the last archive, unarchive, delete or save.
    @State private var commandNotice: String?

    private var isChanged: Bool {
        project.map { $0.name != name || ($0.description ?? "") != description || $0.colorHex != colorHex } ?? true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 12) {
                GridRow {
                    label("Name")
                    TextField("Single word, typed as @Name", text: $name).textFieldStyle(.roundedBorder)
                }
                // An empty name only disables the button.
                if let nameError, nameError != .emptyName {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        NoticeLabel(text: nameError.notice)
                    }
                }
                GridRow {
                    label("Description")
                    TextField("Optional, e.g. the full name", text: $description).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    label("Colour")
                    colorChoice
                }
            }
            HStack {
                Spacer()
                Button(project == nil ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(nameError != nil || !isChanged)
            }
            if let commandNotice {
                NoticeLabel(text: commandNotice)
            }
            if let project {
                Divider()
                lifecycle(of: project)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private var colorChoice: some View {
        HStack(spacing: 8) {
            ForEach(ProjectPalette.colors, id: \.self) { hex in
                Button { colorHex = hex } label: {
                    Circle().fill(Color(hex: hex)).frame(width: 18, height: 18)
                        .padding(3)
                        .overlay { if hex == colorHex { Circle().strokeBorder(.primary, lineWidth: 1.5) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(hex == colorHex ? .isSelected : [])
            }
            ColorPicker(selection: Binding(get: { Color(hex: colorHex) }, set: { colorHex = $0.hex }), supportsOpacity: false) {
                EmptyView()
            }
            .labelsHidden()
            .help("Other colour")
        }
    }

    @ViewBuilder private func lifecycle(of project: MockProject) -> some View {
        let hasTimeEntries = store.hasTimeEntries(projectID: project.id)
        VStack(alignment: .leading, spacing: 6) {
            Button(project.isArchived ? "Unarchive" : "Archive") {
                perform { try store.setProject(project.id, archived: !project.isArchived) }
            }
            caption("Archived Projects are not offered in the Input Line but stay in Reports.")
        }
        VStack(alignment: .leading, spacing: 6) {
            Button("Delete", role: .destructive) { perform { try store.deleteProject(project.id) } }
                .disabled(hasTimeEntries)
            if hasTimeEntries {
                caption("This Project has Time Entries and cannot be deleted. Archive it instead.")
            }
        }
    }

    /// Runs a Project command and shows its refusal, if any.
    private func perform(_ command: () throws -> Void) {
        do {
            try command()
            commandNotice = nil
        } catch {
            commandNotice = (error as? ProjectError)?.notice
                ?? String(localized: "The change could not be saved.", comment: "Project notice")
        }
    }

    private func save() {
        perform {
            let id = try store.saveProject(project?.id, name: name, description: description, colorHex: colorHex)
            // Show what was stored (without "@" and surrounding spaces).
            name = store.data.project(id)?.name ?? name
            description = store.data.project(id)?.description ?? ""
            didSave(id)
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

    /// The first colour no Project has yet.
    static func next(in projects: [MockProject]) -> String {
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
        }
    }
}
