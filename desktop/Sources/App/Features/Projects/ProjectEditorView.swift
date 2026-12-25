import AppKit
import SwiftUI

/// The application editor form, using project-relative paths instead of HOME/XDG.
struct ProjectEditorView: View {
    @Environment(\.workspaceTheme) private var theme
    let model: ProjectsModel
    @State var project: MackeepProject
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceForm {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldInfoLabel(
                            title: L10n.string("projects.name"),
                            hint: L10n.string("editor.name.placeholder"))
                        LeadingTextField(text: $project.name)
                            .appFieldStyle()
                            .accessibilityLabel(L10n.string("projects.name"))
                            .accessibilityIdentifier("projects.editor.name")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldInfoLabel(
                            title: L10n.string("projects.root"),
                            hint: L10n.string("projects.paths.help"))
                        FolderField(
                            path: $project.root, title: L10n.string("projects.root"),
                            choose: L10n.string("projects.chooseRoot")
                        )
                        .accessibilityIdentifier("projects.editor.root")
                    }
                } header: {
                    BlockHeader(
                        title: L10n.string("section.projects.title"),
                        description: L10n.string("projects.paths.help"))
                }
                if !model.templates.isEmpty {
                    Section(L10n.string("templates.title")) {
                        ForEach(model.templates) { rule in
                            Toggle(isOn: membership($project.templates, id: rule.id)) {
                                HStack {
                                    Text(rule.name)
                                    if !rule.enabled {
                                        Text(L10n.string("projects.filter.disabled"))
                                            .foregroundStyle(theme.muted)
                                    }
                                }
                            }.toggleStyle(.checkbox)
                        }
                    }
                }
                Section {
                    PathEditorView(
                        paths: Binding(get: { paths }, set: { project.files = $0.map(\.path) }),
                        isXDG: false,
                        onAdd: { path in
                            if !project.files.contains(path) { project.files.append(path) }
                        },
                        onRemove: { path in project.files.removeAll { $0 == path.path } })
                } header: {
                    BlockHeader(
                        title: L10n.string("editor.section.configurationFiles"),
                        description: L10n.string("projects.paths.help"))
                }
                Section {
                    ExclusionsEditorView(
                        paths: paths, patterns: $project.exclude, isXDG: false,
                        projectRoot: root)
                } header: {
                    BlockHeader(
                        title: L10n.string("editor.section.exclude"),
                        description: L10n.string("projects.paths.help"))
                }
            }
            Divider()
            WorkspaceActionBar {
                Spacer(minLength: 12)
                Button(L10n.string("editor.create.cancel"), role: .cancel) { dismiss() }
                EditorSaveButtons(canSave: model.canSave(project) && !model.isWorking) { action in
                    let draft = project
                    Task {
                        let saved = await model.save(draft)
                        if saved && action == .saveAndClose { dismiss() }
                    }
                }
            }
        }
        .frame(minWidth: 720, minHeight: 520)
        .workspaceCanvas()
        .navigationTitle(L10n.string("projects.editor.title"))
        .appControlSize()
        .disabled(model.isWorking)
        .interactiveDismissDisabled(model.isWorking)
        .appError(Binding(get: { model.presentedError }, set: { model.presentedError = $0 }))
    }

    private var root: URL { URL(fileURLWithPath: project.root, isDirectory: true) }

    private var paths: [EditorPath] {
        project.files.map { EditorPath(path: $0, projectRoot: root) }
    }
}
