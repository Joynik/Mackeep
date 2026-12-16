import AppKit
import SwiftUI

/// The settings of Mackeep.
struct SettingsView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the settings.
    @Bindable var model: SettingsModel

    /// The environment of the view.
    @Environment(AppEnvironment.self) private var environment

    /// The rule of the global exclusions that is written.
    @State private var newExclude: String = ""

    var body: some View {
        WorkspaceForm {
            storage
            ProjectsSettingsSection(model: model)
            Section("SQLite") {
                Toggle(L10n.string("editor.sqlite"), isOn: $model.sqlite.enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: model.sqlite.enabled) { model.save() }
                LabeledContent(L10n.string("settings.sqlite.extensions")) {
                    LeadingTextField(
                        text: $model.sqlite.extensions,
                        onSubmit: { model.save() }, onEditingEnded: { model.save() }
                    )
                    .appFieldStyle()
                    .accessibilityLabel(L10n.string("settings.sqlite.extensions"))
                    .disabled(!model.sqlite.enabled)
                }
                Text(L10n.string("settings.sqlite.help"))
                    .font(.caption)
                    .foregroundStyle(theme.muted)
            }
            exclusions
            AppearanceSettingsSection(environment: environment)
            SecuritySettingsSection(model: model)
            Section {
                locationRows
                if model.isToolSupported && model.mackeepPath == MackeepDiscovery.bundledPath {
                    TerminalLinkRow()
                }
            } header: {
                Label(L10n.string("settings.advanced"), systemImage: "slider.horizontal.3")
                    .foregroundStyle(theme.link)
            }
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 808)
        .frame(maxWidth: .infinity)
        .workspaceCanvas()
        .labeledContentStyle(CenteredSettingsRowStyle())
        .navigationTitle(L10n.string("section.settings.title"))
        .appError($model.presentedError)
        // The controls of the window have the same height, so they line up.
        .appControlSize()
        .disabled(model.isLoading)
        .overlay(alignment: .topTrailing) {
            if model.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .padding(12)
            }
        }
        .onAppear {
            // The settings are read when the section is shown for the
            // first time, the window does not wait for them.
            model.load()
            model.refreshStorage()
        }
    }

    /// The storage of Mackeep.
    private var storage: some View {
        Section {
            LabeledContent(L10n.string("settings.storage.type")) {
                Picker(L10n.string("settings.storage.type"), selection: $model.engine) {
                    ForEach(StorageEngine.allCases) { engine in
                        Text(engine.title).tag(engine)
                    }
                }
                .workspacePicker()
            }
            .onChange(of: model.engine) {
                model.save()
            }

            LabeledContent(L10n.string("settings.storage.available")) {
                StorageStatus(model: model)
            }

            if model.engine == .fileSystem {
                LabeledContent(L10n.string("settings.storage.path")) {
                    HStack(spacing: 8) {
                        LeadingTextField(
                            text: $model.storagePath,
                            onSubmit: { model.save() }, onEditingEnded: { model.save() }
                        )
                        .appFieldStyle()
                        .accessibilityLabel(L10n.string("settings.storage.path"))
                        Button {
                            chooseFolder()
                        } label: {
                            Image(systemName: "folder")
                        }
                        .help(L10n.string("settings.storage.choose"))
                    }
                }
            }

            LabeledContent(L10n.string("settings.storage.directory")) {
                LeadingTextField(
                    text: $model.directory,
                    onSubmit: { model.save() }, onEditingEnded: { model.save() }
                )
                .appFieldStyle()
                .accessibilityLabel(L10n.string("settings.storage.directory"))
            }

            LabeledContent(L10n.string("settings.storage.resolved")) {
                Text(model.backupDirectory)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } header: {
            Label(L10n.string("settings.storage.title"), systemImage: "externaldrive")
                .foregroundStyle(theme.link)
        }
    }

    /// The global exclusion rules.
    private var exclusions: some View {
        Section(L10n.string("settings.exclusions.title")) {
            ForEach(model.configErrors, id: \.self) { error in
                Label {
                    Text(error)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 6) {
                FieldInfoLabel(
                    title: L10n.string("settings.exclusions.rule"),
                    hint: L10n.string("settings.exclusions.placeholder"))
                HStack(spacing: 8) {
                    LeadingTextField(text: $newExclude, monospaced: true)
                        .appFieldStyle()
                        .accessibilityLabel(L10n.string("settings.exclusions.rule"))

                    Button {
                        model.addGlobalExclude(newExclude)
                        newExclude = ""
                        model.save()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(WorkspaceButton(primary: true))
                    .disabled(newExclude.isEmpty)
                    .help(L10n.string("settings.exclusions.add"))
                }
            }

            if model.globalExclude.isEmpty {
                Text(L10n.string("settings.exclusions.empty"))
                    .foregroundStyle(theme.muted)
            } else {
                ForEach(model.globalExclude, id: \.self) { pattern in
                    HStack {
                        Text(pattern)
                            .font(.callout.monospaced())
                        Spacer(minLength: 8)
                        Button {
                            model.removeGlobalExclude(pattern)
                            model.save()
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.muted)
                    }
                    .frame(minHeight: AppControl.height, alignment: .center)
                }
            }
        }
    }

    /// Where the files of Mackeep are.
    @ViewBuilder
    private var locationRows: some View {
        location("settings.locations.config", path: model.configFilePath)
        location("settings.locations.apps", path: model.customAppsDir, id: "settings.customAppsDir")
        location("settings.locations.projects", path: model.projectsFilePath)
    }

    private func location(_ key: String, path: String, id: String? = nil) -> some View {
        LabeledContent(L10n.string(key)) {
            HStack {
                Spacer(minLength: 8)
                Text(path)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(path)
                    .accessibilityIdentifier(id ?? key)
                Button {
                    reveal(path)
                } label: {
                    Image(systemName: "folder")
                }
                .help(L10n.string("settings.locations.reveal"))
                .disabled(path.isEmpty)
            }
        }
    }

    /// Choose the folder of the storage.
    private func chooseFolder() {
        let panel: NSOpenPanel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: EditorPath.homeDirectory.path)
        if panel.runModal() == .OK, let url: URL = panel.url {
            model.storagePath = url.path
            model.save()
        }
    }

    /// Show a path in the Finder.
    private func reveal(_ path: String) {
        guard !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }
}

/// Keep CLI-backed operations unavailable until both installed releases agree.
struct ToolCompatibilityView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        if model.isCheckingTool || (!model.isToolKnown && !model.mackeepPath.isEmpty) {
            ProgressView(L10n.string("settings.tool.checking"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label(
                    L10n.string("settings.tool.versionMismatch"),
                    systemImage: "exclamationmark.triangle"
                )
            } description: {
                Text(model.toolCompatibilityMessage)
            } actions: {
                Button(L10n.string("settings.tool.recheck")) {
                    model.refreshToolCompatibility()
                }
                .disabled(model.mackeepPath.isEmpty)
            }
        }
    }
}

/// Keep labels and controls centered even when their heights differ.
private struct CenteredSettingsRowStyle: LabeledContentStyle {
    @Environment(\.workspaceTheme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center) {
            configuration.label
            Spacer(minLength: 16)
            configuration.content
                .foregroundStyle(theme.muted)
        }
    }
}
