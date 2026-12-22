import SwiftUI

/// The Applications layout, backed by the independent project list.
struct ProjectsView: View {
    @Environment(\.workspaceTheme) private var theme
    @Environment(\.openWindow) private var openWindow
    @Bindable var model: ProjectsModel
    @State private var editing: MackeepProject?
    @State private var deleting: MackeepProject?

    var body: some View {
        WorkspaceSplit {
            VStack(spacing: 0) {
                toolbar
                Divider()
                list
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
                    }
                }
            }

        }
        .navigationTitle(L10n.string("section.projects.title"))
        .task { await model.loadIfNeeded() }
        .disabled(model.isWorking || model.editingTemplate)
        .overlay { if model.isWorking { ProgressView() } }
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

    private var list: some View {
        List(selection: $model.selection) {
            Section {
                ForEach(model.visibleProjects) { project in
                    HStack(spacing: 10) {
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
                        Image(systemName: "folder.fill").font(.title2).foregroundStyle(
                            model.selection == project.id ? theme.text : theme.link)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name).font(.body)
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
                    .padding(.vertical, 9)
                    .browserSelection(model.selection == project.id)
                    .listRowSeparator(.hidden)
                    .tag(project.id)
                    .contextMenu {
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
            } header: {
                Text("\(L10n.string("section.projects.title")): \(model.visibleProjects.count)")
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(theme.panel)
    }

    private func copySelected() {
        guard var copy = model.selectedProject else { return }
        copy.id = UUID().uuidString.lowercased()
        copy.name = ""
        editing = copy
    }
}
