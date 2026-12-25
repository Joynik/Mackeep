import SwiftUI

func membership(_ selection: Binding<[String]?>, id: String) -> Binding<Bool> {
    Binding {
        selection.wrappedValue?.contains(id) == true
    } set: { included in
        var ids = (selection.wrappedValue ?? []).filter { $0 != id }
        if included { ids.append(id) }
        selection.wrappedValue = ids
    }
}

struct TemplatesView: View {
    @Environment(AppEnvironment.self) private var environment
    @Bindable var model: ProjectsModel
    @State private var editing: ProjectTemplate?
    @State private var deleting: ProjectTemplate?
    @Environment(\.workspaceTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.string("templates.title")).font(.title2.bold())
                Spacer()
                Button {
                    editing = ProjectTemplate(projects: [])
                } label: {
                    Label(L10n.string("applications.create.add"), systemImage: "plus")
                }
                .buttonStyle(WorkspaceButton(primary: true))
                .accessibilityIdentifier("templates.create")
            }.padding()
            Divider()
            List(model.templates) { rule in
                row(rule)
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if model.templates.isEmpty && !model.isWorking {
                    ContentUnavailableView(
                        L10n.string("templates.title"), systemImage: "square.stack.3d.up",
                        description: Text(L10n.string("templates.hint")))
                }
            }
        }
        .workspaceCanvas()
        .frame(minWidth: 570, minHeight: 360)
        .task { await model.loadIfNeeded() }
        .disabled(model.isWorking || model.editingProject || environment.backup.isRunning)
        .sheet(item: $editing) { item in
            TemplateEditor(model: model, rule: item)
                .disabled(environment.backup.isRunning)
                .onAppear { model.editingTemplate = true }
                .onDisappear { model.editingTemplate = false }
        }
        .confirmationDialog(
            L10n.string("templates.delete", deleting?.name ?? ""),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            if let item = deleting {
                if !model.members(of: item.id).isEmpty {
                    Button(L10n.string("templates.transfer")) {
                        Task { await model.deleteTemplate(item, transfer: true) }
                    }
                }
                Button(
                    L10n.string(
                        model.members(of: item.id).isEmpty
                            ? "applications.delete" : "templates.drop"),
                    role: .destructive
                ) {
                    Task { await model.deleteTemplate(item, transfer: false) }
                }
            }
            Button(L10n.string("editor.create.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.string("templates.delete.help"))
        }
        .appError(
            Binding(
                get: { editing == nil ? model.presentedError : nil },
                set: { model.presentedError = $0 }))
    }

    private func row(_ rule: ProjectTemplate) -> some View {
        HStack(spacing: 14) {
            Toggle(
                L10n.string("filter.applications.enabled"),
                isOn: Binding(
                    get: { rule.enabled },
                    set: { enabled in
                        var updated = rule
                        updated.enabled = enabled
                        Task { _ = await model.saveTemplate(updated) }
                    })
            ).appSwitchSize().labelsHidden()
            VStack(alignment: .leading, spacing: 5) {
                Text(rule.name).font(.headline)
                HStack(spacing: 16) {
                    Label("\(rule.files.count)", systemImage: "doc")
                    Label("\(rule.exclude.count)", systemImage: "minus.circle")
                    Label("\(model.members(of: rule.id).count)", systemImage: "folder")
                }.font(.caption).foregroundStyle(theme.muted)
            }
            Spacer()
            Button {
                var draft = rule
                draft.projects = model.members(of: rule.id)
                editing = draft
            } label: {
                Label(L10n.string("applications.edit"), systemImage: "pencil")
            }.buttonStyle(WorkspaceButton(compact: true))
            Button(role: .destructive) {
                deleting = rule
            } label: {
                Label(L10n.string("applications.delete"), systemImage: "trash")
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }.padding(.vertical, 9)
    }
}

private struct TemplateEditor: View {
    @Environment(\.workspaceTheme) private var theme
    @Bindable var model: ProjectsModel
    @State var rule: ProjectTemplate
    @State private var previewID: String?

    private var preview: MackeepProject? {
        model.projects.first { $0.id == previewID }
            ?? model.projects.first { rule.projects?.contains($0.id) == true }
            ?? model.projects.first
    }

    private var root: URL? {
        preview.map { URL(fileURLWithPath: $0.root, isDirectory: true) }
    }

    private var paths: [EditorPath] {
        rule.files.map { EditorPath(path: $0, projectRoot: root) }
    }

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceForm {
                Section(L10n.string("templates.title")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.string("templates.name"))
                        LeadingTextField(
                            text: $rule.name, placeholder: L10n.string("templates.name")
                        )
                        .appFieldStyle()
                        .accessibilityLabel(L10n.string("templates.name"))
                        .accessibilityIdentifier("templates.name")
                    }
                    WorkspaceToggle(
                        title: L10n.string("filter.applications.enabled"), isOn: $rule.enabled)
                    if let preview {
                        LabeledContent(L10n.string("templates.preview")) {
                            Picker(
                                L10n.string("templates.preview"),
                                selection: Binding(
                                    get: { preview.id }, set: { previewID = $0 })
                            ) {
                                ForEach(model.projects) { project in
                                    Text(project.name).tag(project.id)
                                }
                            }.workspacePicker()
                        }
                    }
                    Text(L10n.string("templates.hint")).font(.callout).foregroundStyle(theme.muted)
                }
                Section(L10n.string("editor.section.configurationFiles")) {
                    PathEditorView(
                        paths: Binding(get: { paths }, set: { rule.files = $0.map(\.path) }),
                        isXDG: false,
                        onAdd: { path in
                            if !rule.files.contains(path) { rule.files.append(path) }
                        },
                        onRemove: { path in rule.files.removeAll { $0 == path.path } },
                        previewAvailable: root != nil)
                }
                Section(L10n.string("editor.section.exclude")) {
                    ExclusionsEditorView(
                        paths: root == nil
                            ? []
                            : paths.filter {
                                !$0.path.hasPrefix("/")
                                    && !$0.path.split(separator: "/").contains("..")
                            },
                        patterns: $rule.exclude, isXDG: false, projectRoot: root,
                        relativeRules: true
                    )
                    .id(preview?.id)
                }
                Section(
                    "\(L10n.string("section.projects.title")) · \(rule.projects?.count ?? 0) / \(model.projects.count)"
                ) {
                    LazyVGrid(
                        columns: [
                            GridItem(.adaptive(minimum: 190), spacing: 18, alignment: .leading)
                        ],
                        alignment: .leading, spacing: 10
                    ) {
                        ForEach(
                            model.projects.sorted {
                                $0.name.localizedStandardCompare($1.name) == .orderedAscending
                            }
                        ) { project in
                            Toggle(isOn: membership($rule.projects, id: project.id)) {
                                Text(project.name).lineLimit(1).truncationMode(.middle)
                            }
                            .toggleStyle(.checkbox)
                            .help(project.name + "\n" + project.root)
                        }
                    }
                }
            }
            Divider()
            WorkspaceActionBar {
                Spacer()
                Button(L10n.string("editor.create.cancel"), role: .cancel) { dismiss() }
                Button(L10n.string("editor.save")) {
                    let draft = rule
                    Task { if await model.saveTemplate(draft) { dismiss() } }
                }
                .accessibilityIdentifier("templates.save")
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(WorkspaceButton(primary: true))
                .disabled(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(minWidth: 720, minHeight: 560)
        .workspaceCanvas()
        .disabled(model.isWorking)
        .appError($model.presentedError)
    }
}
