import SwiftUI

/// The Applications layout, backed by the independent project list.
struct ProjectsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.workspaceTheme) private var theme
    @Environment(\.openWindow) private var openWindow
    @Bindable var model: ProjectsModel
    @State private var recovering = false
    @State private var editing: MackeepProject?
    @State private var deleting: MackeepProject?

    var body: some View {
        WorkspaceSplit {
            VStack(spacing: 0) {
                toolbar
                Divider()
                let visible = model.visibleProjects
                list(visible)
                Divider()
                BrowserFooter(
                    title: L10n.string("projects.count", visible.count),
                    enabled: visible.count(where: \.enabled))
            }
        } detail: {
            Group {
                if let project = model.selectedProject {
                    ProjectDetailView(
                        project: project, templates: model.templates, onEdit: { editing = project },
                        onCopy: { copySelected() }, onDelete: { deleting = project })
                } else {
                    ContentUnavailableView {
                        Label(L10n.string("section.projects.title"), systemImage: "folder")
                    } description: {
                        Text(L10n.string("projects.empty"))
                    } actions: {
                        if model.projects.isEmpty {
                            Button(L10n.string("versions.recover")) { recovering = true }
                        }
                    }
                }
            }

        }
        .navigationTitle(L10n.string("section.projects.title"))
        .task { await model.loadIfNeeded() }
        .disabled(model.isWorking || model.editingTemplate)
        .overlay { if model.isWorking { ProgressView() } }
        .sheet(isPresented: $recovering) {
            ProjectRecoveryView(model: model)
                .onAppear { model.editingProject = true }
                .onDisappear { model.editingProject = false }
        }
        .sheet(item: $editing) { project in
            ProjectEditorView(model: model, project: project)
                .onAppear { model.editingProject = true }
                .onDisappear { model.editingProject = false }
        }
        .confirmationDialog(
            L10n.string("projects.delete.confirm", deleting?.name ?? ""),
            isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            if let project = deleting {
                Button(L10n.string("applications.delete"), role: .destructive) {
                    Task { await model.delete(project) }
                }
            }
        } message: {
            Text(L10n.string("projects.delete.help"))
        }
        .appError(
            Binding(
                get: { editing == nil ? model.presentedError : nil },
                set: { model.presentedError = $0 })
        )
        .appControlSize()
    }

    private var toolbar: some View {
        BrowserTools(
            search: $model.search, placeholder: L10n.string("projects.search"),
            filter: L10n.string("projects.filter") + " · " + model.filter.title,
            active: model.filter != .all, selection: $model.filter,
            options: ProjectsModel.Filter.allCases, title: \.title
        ) {
            Button {
                openWindow(id: "templates")
            } label: {
                Label(L10n.string("templates.title"), systemImage: "square.stack.3d.up")
            }
            .buttonStyle(WorkspaceButton(compact: true))
            .help(L10n.string("templates.title"))
            .accessibilityIdentifier("projects.templates")
            Button {
                editing = MackeepProject()
            } label: {
                Label(
                    L10n.string("applications.create.add"),
                    systemImage: "plus"
                )
            }
            .buttonStyle(WorkspaceButton(primary: true, compact: true))
            .help(L10n.string("applications.create.add"))
            .accessibilityIdentifier("projects.create.button")

        }
    }

    private func list(_ visible: [MackeepProject]) -> some View {
        List(selection: $model.selection) {
            ForEach(visible) { project in
                HStack(spacing: 10) {
                    inclusionToggle(project)
                    Image(systemName: "folder.fill").font(.title2).foregroundStyle(
                        model.selection == project.id ? theme.text : theme.link
                    ).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name).font(.body.weight(.medium)).lineLimit(1).help(
                            project.name)
                        Text(project.root)
                            .font(.caption)
                            .foregroundStyle(
                                model.selection == project.id
                                    ? theme.text : theme.muted
                            )
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { editing = project }
                }
                .padding(.vertical, AppControl.itemSpacing)
                .browserSelection(model.selection == project.id)
                .listRowSeparator(.hidden)
                .tag(project.id)
                .contextMenu {
                    Button(L10n.string("backup.restore") + "…") {
                        environment.backup.restoreStart = RestoreStart(
                            owner: "project:" + project.id)
                    }
                    Divider()
                    Button(L10n.string("applications.edit")) { editing = project }
                    Button(L10n.string("applications.copy")) {
                        model.selection = project.id
                        copySelected()
                    }
                    Button(L10n.string("applications.delete"), role: .destructive) {
                        deleting = project
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(theme.panel)
    }

    private func inclusionToggle(_ project: MackeepProject) -> some View {
        Toggle(
            "",
            isOn: Binding(
                get: { project.enabled },
                set: { enabled in
                    Task { await model.setEnabled(enabled, project: project) }
                })
        )
        .labelsHidden()
        .toggleStyle(.checkbox)
        .accessibilityLabel(L10n.string("projects.include"))
    }

    private func copySelected() {
        guard var copy = model.selectedProject else { return }
        copy.id = UUID().uuidString.lowercased()
        copy.name = L10n.string("editor.copyName", copy.name)
        editing = copy
    }
}
