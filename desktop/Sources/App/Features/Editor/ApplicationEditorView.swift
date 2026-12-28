import SwiftUI

/// The editor of the config file of an application.
struct ApplicationEditorView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the editor.
    @Bindable var model: ApplicationEditorModel
    @Environment(AppEnvironment.self) private var environment

    /// The error shown to the user, when there is one.
    @State private var presentedError: AppError?

    @Environment(\.dismiss) private var dismiss
    /// Preserve the requested action while the user resolves an external edit.
    @State private var reloadAction: EditorSaveAction?

    @FocusState private var editingText: Bool
    /// Whether the window of the search is shown.
    @State private var showsSearch = false

    /// The model of the search of the files.
    @State private var search = ApplicationSearchModel()

    var body: some View {
        VStack(spacing: 0) {
            toolbar.background(theme.panel)
            Divider()
            content
            Divider()
            footer
        }
        .frame(minWidth: 720, minHeight: 520)
        .workspaceCanvas()
        .disabled(environment.backup.isRunning)
        .navigationTitle(model.title)
        // The controls of the window have the same height, so they line up.
        .appControlSize()
        .appError($presentedError)
        .sheet(isPresented: $showsSearch) {
            ApplicationSearchView(model: search, editor: model)
                .onAppear {
                    setThePathsOfTheSearch()
                    search.start()
                }
                .onDisappear { search.cancel() }
        }
        .alert(
            L10n.string("editor.reload.title"),
            isPresented: Binding(
                get: { reloadAction != nil }, set: { if !$0 { reloadAction = nil } }),
            presenting: reloadAction
        ) { action in
            Button(L10n.string("editor.reload.reload")) {
                reload()
            }
            Button(L10n.string("editor.reload.overwrite"), role: .destructive) {
                save(action, overwrite: true)
            }
            Button(L10n.string("editor.reload.cancel"), role: .cancel) {}
        } message: { _ in
            Text(L10n.string("editor.reload.message"))
        }
        .onAppear { model.validate() }
        .onDisappear { environment.applications.releaseEditor(model) }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            model.validate()
            if reloadAction == nil && model.hasChangedOutside() { reloadAction = .save }
        }
    }

    /// The tools of the editor.
    private var toolbar: some View {
        HStack(spacing: 8) {
            Button {
                openTheSearch()
            } label: {
                Label(
                    L10n.string("editor.search.button"),
                    systemImage: "magnifyingglass"
                )
            }
            .help(L10n.string("editor.search.button"))
            .buttonStyle(WorkspaceButton(compact: true))

            Spacer(minLength: 12)

            WorkspaceSegments(
                second: $model.isTextMode,
                titles: (
                    L10n.string("editor.mode.form"), L10n.string("editor.mode.text")
                )
            )
            .frame(width: 200)
        }
        .padding(.vertical, AppControl.barInset).padding(.horizontal, AppControl.formInset)
        .onChange(of: model.paths) {
            if showsSearch { setThePathsOfTheSearch() }
        }
        .onChange(of: model.xdgPaths) {
            if showsSearch { setThePathsOfTheSearch() }
        }
    }

    /// Open the window that finds the files of the application.
    private func openTheSearch() {
        // The folders of the application are searched, they are read here,
        // the paths of the application are not changed when the window opens.
        showsSearch = true
    }

    /// Tell the search which files of the application it has to look at.
    private func setThePathsOfTheSearch() {
        search.setPaths(
            model.paths,
            xdgPaths: model.xdgPaths
        )
    }

    /// The form or the text of the config file.
    @ViewBuilder
    private var content: some View {
        if model.isTextMode {
            textEditor
        } else {
            form
        }
    }

    /// The form of the config file.
    private var form: some View {
        WorkspaceForm {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    FieldInfoLabel(
                        title: L10n.string("editor.create.name.placeholder"),
                        hint: L10n.string("editor.name.placeholder"))
                    LeadingTextField(
                        text: Binding(
                            get: { model.displayName },
                            set: { newValue in
                                model.remember()
                                model.displayName = newValue
                            }
                        )
                    )
                    .appFieldStyle()
                    .accessibilityLabel(L10n.string("editor.create.name.placeholder"))
                    .accessibilityIdentifier("editor.name")
                }
            } header: {
                BlockHeader(
                    title: L10n.string("editor.section.application"),
                    description: L10n.string("editor.section.application.description")
                )
            }

            Section {
                PathEditorView(
                    paths: Binding(
                        get: { model.paths },
                        set: { newValue in
                            model.remember()
                            model.paths = newValue
                        }
                    ),
                    isXDG: false,
                    onAdd: { path in
                        model.remember()
                        model.addPath(path, isXDG: false)
                    },
                    onRemove: { path in
                        model.remember()
                        model.removePath(path)
                    },
                    sqliteExtensions: environment.settings.sqlite.activeExtensions
                )
            } header: {
                BlockHeader(
                    title: L10n.string("editor.section.configurationFiles"),
                    description: L10n.string(
                        "editor.section.configurationFiles.description"
                    )
                )
            }

            Section {
                PathEditorView(
                    paths: Binding(
                        get: { model.xdgPaths },
                        set: { newValue in
                            model.remember()
                            model.xdgPaths = newValue
                        }
                    ),
                    isXDG: true,
                    onAdd: { path in
                        model.remember()
                        model.addPath(path, isXDG: true)
                    },
                    onRemove: { path in
                        model.remember()
                        model.removePath(path)
                    },
                    sqliteExtensions: environment.settings.sqlite.activeExtensions
                )
            } header: {
                BlockHeader(
                    title: L10n.string("editor.section.xdgConfigurationFiles"),
                    description: L10n.string(
                        "editor.section.xdgConfigurationFiles.description"
                    )
                )
            }

            Section {
                ExclusionsEditorView(
                    paths: model.paths,
                    patterns: Binding(
                        get: { model.excludes },
                        set: { newValue in
                            model.remember()
                            model.setExcludes(newValue, isXDG: false)
                        }
                    ),
                    isXDG: false,
                    globalPatterns: model.globalExcludes(isXDG: false)
                )
            } header: {
                BlockHeader(
                    title: L10n.string("editor.section.exclude"),
                    description: L10n.string("editor.section.exclude.description")
                )
            }

            Section {
                ExclusionsEditorView(
                    paths: model.xdgPaths,
                    patterns: Binding(
                        get: { model.xdgExcludes },
                        set: { newValue in
                            model.remember()
                            model.setExcludes(newValue, isXDG: true)
                        }
                    ),
                    isXDG: true,
                    globalPatterns: model.globalExcludes(isXDG: true)
                )
            } header: {
                BlockHeader(
                    title: L10n.string("editor.section.xdgExclude"),
                    description: L10n.string("editor.section.xdgExclude.description")
                )
            }
        }
    }
}

extension ApplicationEditorView {
    /// The text of the config file.
    private var textEditor: some View {
        VStack(spacing: 0) {
            TextEditor(
                text: Binding(
                    get: { model.text },
                    set: { newValue in
                        model.remember()
                        model.text = newValue
                    }
                )
            )
            .font(.body.monospaced())
            .scrollContentBackground(.hidden)
            .multilineTextAlignment(.leading)
            // The native text editor already adds its own horizontal inset.
            .padding(.horizontal, 3)
            .padding(.vertical, AppControl.fieldInset)
            .focused($editingText).inputSurface(focused: editingText).padding(AppControl.formInset)
            .accessibilityLabel(L10n.string("editor.text.label"))
        }
    }

    /// The bottom bar of the editor.
    private var footer: some View {
        WorkspaceActionBar {
            if !model.issues.isEmpty {
                Label(
                    L10n.string(
                        "editor.issues.count",
                        model.issues.count
                    ),
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(theme.warning)
            }

            Spacer(minLength: 12)

            if model.hasUnsavedChanges {
                Text(L10n.string("editor.unsaved"))
                    .font(.caption)
                    .foregroundStyle(theme.muted)
            }

            Button(L10n.string("editor.undo")) {
                model.undo()
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!model.canUndo)

            EditorSaveButtons(canSave: model.canSave) { action in
                save(action)
            }
        }
    }

    /// Write the config file.
    private func save(_ action: EditorSaveAction, overwrite: Bool = false) {
        guard !environment.backup.isRunning else { return }
        if !overwrite && model.hasChangedOutside() {
            reloadAction = action
            return
        }
        do {
            try model.save(overwrite: overwrite)
            if action == .saveAndClose { dismiss() }
        } catch {
            presentedError = AppError(
                title: L10n.string("error.save.title"),
                message: error.localizedDescription
            )
        }
    }

    /// Read the config file again.
    private func reload() {
        do {
            try model.reload()
        } catch {
            presentedError = AppError(
                title: L10n.string("error.load.title"),
                message: error.localizedDescription
            )
        }
    }
}

/// The title of a block of the config file, with its description.
struct BlockHeader: View {
    @Environment(\.workspaceTheme) private var theme
    /// The title of the block.
    let title: String

    /// What the block does, in a few words.
    let description: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(description)
                .font(.caption)
                .foregroundStyle(theme.muted)
        }
        .textCase(nil)
    }
}
