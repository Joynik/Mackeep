import AppKit
import SwiftUI

/// The settings of Mackeep.
struct SettingsView: View {
    /// The model of the settings.
    @Bindable var model: SettingsModel

    /// The environment of the view.
    @Environment(AppEnvironment.self) private var environment

    /// The rule of the global exclusions that is written.
    @State private var newExclude: String = ""

    /// The same inset on both sides of every settings row.
    private let rowInsets = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)

    var body: some View {
        Form {
            storage
                .listRowInsets(rowInsets)
            ProjectsSettingsSection(model: model)
                .listRowInsets(rowInsets)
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
                    .foregroundStyle(.secondary)
            }
            .listRowInsets(rowInsets)
            exclusions
                .listRowInsets(rowInsets)
            AppearanceSettingsSection(environment: environment)
                .listRowInsets(rowInsets)
            SecuritySettingsSection(model: model)
                .listRowInsets(rowInsets)
            Section(L10n.string("settings.advanced")) {
                locationRows
                ToolSettingsRows(model: model)
            }
            .listRowInsets(rowInsets)
        }
        .formStyle(.grouped)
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
        }
    }

    /// The storage of Mackeep.
    private var storage: some View {
        Section(L10n.string("settings.storage.title")) {
            Picker(L10n.string("settings.storage.type"), selection: $model.engine) {
                ForEach(StorageEngine.allCases) { engine in
                    Text(engine.title).tag(engine)
                }
            }
            .onChange(of: model.engine) {
                model.save()
            }

            LabeledContent(L10n.string("settings.storage.available")) {
                Label(
                    model.engine.isAvailable
                        ? L10n.string("settings.storage.yes")
                        : L10n.string("settings.storage.no"),
                    systemImage: model.engine.isAvailable
                        ? "checkmark.circle.fill"
                        : "xmark.circle.fill"
                )
                .foregroundStyle(model.engine.isAvailable ? .green : .orange)
            }

            if model.engine == .fileSystem {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.string("settings.storage.path"))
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

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.string("settings.storage.directory"))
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
                    .disabled(newExclude.isEmpty)
                    .help(L10n.string("settings.exclusions.add"))
                }
            }

            if model.globalExclude.isEmpty {
                Text(L10n.string("settings.exclusions.empty"))
                    .foregroundStyle(.secondary)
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
                        .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: AppControl.height, alignment: .center)
                    .listRowInsets(rowInsets)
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
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center) {
            configuration.label
            Spacer(minLength: 16)
            configuration.content
                .foregroundStyle(.secondary)
        }
    }
}
