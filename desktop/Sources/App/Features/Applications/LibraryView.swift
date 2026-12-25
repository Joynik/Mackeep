import SwiftUI

/// The independently updatable library of application definitions.
struct LibraryView: View {
    @Environment(\.workspaceTheme) private var theme
    @Bindable var model: ApplicationsModel
    @Environment(AppEnvironment.self) private var environment
    @State private var searchText = ""
    @State private var showsInstalled = false
    @State private var definitionToRemove: MackeepApplication?

    private var isBusy: Bool { model.isCheckingLibrary || model.isUpdatingLibrary }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                LeadingTextField(
                    text: $searchText,
                    placeholder: L10n.string("applications.search.placeholder")
                )
                .appFieldStyle(search: true)
                .frame(minWidth: 140, maxWidth: .infinity)
                .accessibilityLabel(L10n.string("applications.search.placeholder"))
                Toggle(
                    L10n.string("filter.applications.installed"),
                    isOn: $showsInstalled
                )
                .appSwitchSize()
                .font(.body)
                .fixedSize()
                Button {
                    Task { await model.updateLibrary() }
                } label: {
                    HStack(spacing: 6) {
                        Label(
                            L10n.string("applications.library.update"),
                            systemImage: "arrow.down.circle"
                        )
                        if !model.libraryUpdates.isEmpty {
                            Text(model.libraryUpdates.count, format: .number)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(theme.accent, in: Circle())
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                }
                .fixedSize()
                .disabled(isBusy || model.libraryUpdates.isEmpty || environment.backup.isRunning)
                .accessibilityIdentifier("applications.library.update")
                Button {
                    Task { await model.checkLibraryUpdates(force: true) }
                } label: {
                    Label(
                        L10n.string("applications.library.checkUpdates"),
                        systemImage: "arrow.clockwise"
                    )
                }
                .fixedSize()
                .disabled(isBusy)
                .help(L10n.string("applications.library.checkUpdates"))
                .accessibilityLabel(L10n.string("applications.library.checkUpdates"))
                .accessibilityIdentifier("applications.library.checkUpdates")
            }
            .buttonStyle(WorkspaceButton(compact: true))
            .appControlSize()
            .padding(16)
            Divider()

            let newItems = availableNew
            let items = available
            List {
                ForEach(newItems) { definition in
                    newDefinitionRow(definition)
                }
                ForEach(items, id: \.name) { application in
                    LibraryDefinitionRow(
                        application: application,
                        model: model,
                        isBusy: isBusy,
                        isBackupRunning: environment.backup.isRunning,
                        onRemove: { definitionToRemove = application }
                    )
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.panel)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .overlay {
                if items.isEmpty && newItems.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            Divider()
            libraryStatus(count: items.count + newItems.count)
        }
        .frame(minWidth: 820, minHeight: 420)
        .workspaceCanvas()
        .accessibilityIdentifier("applications.library.window")
        .confirmationDialog(
            L10n.string(
                "applications.library.removeConfirm", definitionToRemove?.displayName ?? ""),
            isPresented: Binding(
                get: { definitionToRemove != nil },
                set: { if !$0 { definitionToRemove = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("applications.library.removeDefinition"), role: .destructive) {
                if let definition = definitionToRemove {
                    Task { await model.removeLibraryDefinition(definition) }
                }
                definitionToRemove = nil
            }
            .disabled(isBusy || environment.backup.isRunning)
            Button(L10n.string("editor.create.cancel"), role: .cancel) {
                definitionToRemove = nil
            }
        } message: {
            Text(L10n.string("applications.library.removeExplanation"))
        }
        .task {
            guard !EditorPath.isTesting else { return }
            await model.checkLibraryUpdates()
        }
    }

    private func newDefinitionRow(_ definition: NewLibraryDefinition) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AppBadge(name: definition.displayName, size: 36)
                Text(definition.displayName)
                Spacer()
                Label(L10n.string("applications.library.new"), systemImage: "sparkle")
                    .foregroundStyle(theme.link)
                    .accessibilityIdentifier("applications.library.new")
                Button {
                    Task { await model.updateLibrary(application: definition.name) }
                } label: {
                    Label(
                        L10n.string("applications.library.download"),
                        systemImage: "arrow.down.circle")
                }
                .disabled(isBusy || environment.backup.isRunning)
                .accessibilityIdentifier("applications.library.download")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            Divider()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func libraryStatus(count: Int) -> some View {
        HStack(spacing: 8) {
            if isBusy {
                ProgressView().controlSize(.small)
                Text(
                    L10n.string(
                        model.isUpdatingLibrary
                            ? "applications.library.updating" : "applications.library.checking"
                    ))
            } else if let error = model.libraryError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(theme.destructive)
                    .textSelection(.enabled)
            } else if let checkedAt = model.libraryCheckedAt {
                Text(L10n.string("applications.library.checked"))
                Text(checkedAt, style: .time)
            }
            Spacer(minLength: 0)
            Text(L10n.string("applications.count", count)).monospacedDigit()
        }
        .font(.callout)
        .foregroundStyle(theme.muted)
        .padding(12)
    }

    /// Installation cannot be inferred until a new definition's paths are downloaded.
    private var availableNew: [NewLibraryDefinition] {
        guard !showsInstalled else { return [] }
        let knownNames = Set(model.applications.map(\.name))
        return model.newLibraryDefinitions
            .filter { !knownNames.contains($0.name) }
            .filter {
                searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText)
                    || $0.displayName.localizedCaseInsensitiveContains(searchText)
            }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private var available: [MackeepApplication] {
        model.applications
            .filter { !$0.isCustom }
            .filter { application in
                if showsInstalled && !model.isInstalled(application) { return false }
                guard !searchText.isEmpty else { return true }
                return application.name.localizedCaseInsensitiveContains(searchText)
                    || application.displayName.localizedCaseInsensitiveContains(searchText)
            }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }
}

/// A row of the list of the applications.
struct ApplicationRow: View {
    @Environment(\.workspaceTheme) private var theme
    /// The application.
    let application: MackeepApplication

    /// The model of the list.
    let model: ApplicationsModel

    /// Open the editor without delaying clicks on the toggle.
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                "",
                isOn: Binding(
                    get: { model.isEnabled(application) },
                    set: { model.setEnabled($0, for: application) }
                )
            )
            .labelsHidden()
            .toggleStyle(.checkbox)
            .accessibilityLabel(
                L10n.string("applications.sync.label", application.displayName)
            )

            AppBadge(name: application.displayName)
            Text(application.displayName)
                .font(.body.weight(.medium)).lineLimit(1).help(application.name)
                .accessibilityIdentifier("applications.list.item")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: onEdit)
            if let error = application.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(
                    theme.destructive
                ).help(
                    error)
            }
            let source = L10n.string(
                application.isCustom ? "applications.source.custom" : "applications.library.button")
            Image(systemName: application.isCustom ? "person.crop.circle" : "books.vertical")
                .frame(width: 18)
                .foregroundStyle(model.selection == application.name ? theme.text : theme.muted)
                .accessibilityLabel(source)
                .help(source)
        }
        .padding(.vertical, 8)
        .browserSelection(model.selection == application.name)
    }
}

private struct LibraryDefinitionRow: View {
    @Environment(\.workspaceTheme) private var theme
    let application: MackeepApplication
    let model: ApplicationsModel
    let isBusy: Bool
    let isBackupRunning: Bool
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AppBadge(name: application.displayName, size: 36)
                Text(application.displayName).font(.body.weight(.medium))
                Spacer()
                if model.removedLibraryDefinitions.contains(application.name) {
                    Label(
                        L10n.string("applications.library.removed"),
                        systemImage: "minus.circle"
                    )
                    .font(.callout)
                    .foregroundStyle(theme.warning)
                    .accessibilityIdentifier("applications.library.removed")
                } else if model.libraryUpdates.contains(application.name) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.callout)
                        .foregroundStyle(theme.link)
                        .help(L10n.string("applications.library.updateAvailable"))
                        .accessibilityLabel(L10n.string("applications.library.updateAvailable"))
                        .accessibilityIdentifier("applications.library.updateAvailable")
                }
                if model.isInstalled(application) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(theme.link)
                        .help(L10n.string("applications.installed.label"))
                        .accessibilityLabel(L10n.string("applications.installed.label"))
                }
                if model.isListed(application) {
                    Label(L10n.string("applications.library.added"), systemImage: "checkmark")
                        .foregroundStyle(theme.success)
                        .frame(width: 132, height: AppControl.height)
                        .background(theme.soft, in: RoundedRectangle(cornerRadius: 6))
                } else if !model.removedLibraryDefinitions.contains(application.name) {
                    Button {
                        model.addToTheList(application)
                    } label: {
                        Label(L10n.string("applications.library.addOne"), systemImage: "plus")
                            .frame(width: 116)
                    }
                    .buttonStyle(WorkspaceButton(compact: true))
                    .accessibilityIdentifier("applications.library.add")
                }
                if model.removedLibraryDefinitions.contains(application.name) {
                    Button(L10n.string("applications.library.removeDefinition")) {
                        onRemove()
                    }
                    .disabled(isBusy || isBackupRunning)
                    .accessibilityIdentifier("applications.library.removeDefinition")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            Divider()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}
