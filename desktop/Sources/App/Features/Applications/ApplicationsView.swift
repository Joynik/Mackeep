import SwiftUI

/// The sheet that is shown above the list of the applications.
enum ApplicationsSheet: Identifiable {
    /// The sheet that creates an application, or that copies one.
    case creator(ApplicationCreatorModel)

    var id: String {
        switch self {
        case .creator(let model): "creator-\(model.id)"
        }
    }
}

/// The list of the applications of Mackeep.
struct ApplicationsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.workspaceTheme) private var theme
    /// The model of the list.
    @Bindable var model: ApplicationsModel

    /// Opens the window of the editor.
    @Environment(\.openWindow) private var openWindow

    /// The sheet that is shown.
    @State private var sheet: ApplicationsSheet?

    /// The application that is deleted, when the confirmation is shown.
    @State private var applicationToDelete: MackeepApplication?

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            let visible = model.visibleApplications
            list(visible)
            Divider()
            BrowserFooter(
                title: L10n.string("applications.count", visible.count),
                enabled: visible.count(where: model.isEnabled))
        }
        .navigationTitle(L10n.string("section.applications.title"))
        .appError($model.presentedError)
        .sheet(item: $sheet) { presented in
            switch presented {
            case .creator(let creator):
                ApplicationCreatorView(
                    model: creator,
                    existing: Set(model.applications.filter(\.isCustom).map(\.name)),
                    library: libraryNames,
                    onCreate: { name in
                        sheet = nil
                        Task {
                            if await model.reload() {
                                model.selection = name
                                openWindow(value: name)
                            }
                        }
                    }
                )
            }
        }
        .task {
            guard !EditorPath.isTesting else { return }
            await model.checkLibraryUpdates()
        }
        .onChange(of: model.copyRequest) { _, application in
            guard let application: MackeepApplication = application else { return }
            openTheCopy(of: application)
        }
        .confirmationDialog(
            L10n.string(
                "applications.delete.confirm", model.selectedApplication?.displayName ?? ""),
            isPresented: Binding(
                get: { applicationToDelete != nil },
                set: { if !$0 { applicationToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("applications.delete"), role: .destructive) {
                if let application: MackeepApplication = applicationToDelete {
                    model.delete(application)
                }
                applicationToDelete = nil
            }
            Button(L10n.string("editor.create.cancel"), role: .cancel) {
                applicationToDelete = nil
            }
        }
    }

    /// The tools of the list.
    private var toolbar: some View {
        BrowserTools(
            search: $model.searchText, placeholder: L10n.string("applications.search.placeholder"),
            filter: L10n.string("applications.filter.label") + " · " + model.filter.title,
            active: model.filter != .all, selection: $model.filter,
            options: ApplicationFilter.allCases, title: \.title
        ) {
            Button {
                openWindow(id: "library")
            } label: {
                HStack(spacing: 6) {
                    Label(
                        L10n.string("applications.library.button"),
                        systemImage: "books.vertical"
                    )
                    if !model.libraryUpdates.isEmpty {
                        Text(model.libraryUpdates.count, format: .number)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .foregroundStyle(.white)
                            .background(.tint, in: Capsule())
                            .accessibilityLabel(
                                L10n.string("applications.library.updateAvailable")
                            )
                            .accessibilityIdentifier("applications.library.badge")
                    }
                }
            }
            .help(L10n.string("applications.library.button"))
            .accessibilityLabel(L10n.string("applications.library.button"))
            .accessibilityIdentifier("applications.library.button")

            Button {
                sheet = .creator(
                    ApplicationCreatorModel(directory: model.customAppsDirectory)
                )
            } label: {
                Label(
                    L10n.string("applications.create.add"),
                    systemImage: "plus"
                )
            }
            .buttonStyle(WorkspaceButton(primary: true, compact: true))
            .help(L10n.string("applications.create.add"))
            .accessibilityIdentifier("applications.create.button")

        }
    }

    /// Copy the selected application, so it can be changed.
    private func copySelected() {
        guard let application: MackeepApplication = model.selectedApplication else {
            return
        }
        openTheCopy(of: application)
    }

    /// Delete the selected application.
    ///
    /// The applications of the user are deleted with their config file, the
    /// ones of the library are only removed from the list.
    private func deleteSelected() {
        guard let application: MackeepApplication = model.selectedApplication else {
            return
        }

        if application.isCustom {
            // The file is deleted, the user is asked first
            applicationToDelete = application
            return
        }

        model.delete(application)
    }

    private var libraryNames: [String: String] {
        var names: [String: String] = [:]
        for item in model.newLibraryDefinitions { names[item.name] = item.displayName }
        for app in model.applications where !app.isCustom { names[app.name] = app.displayName }
        return names
    }

    /// Open the sheet that copies an application.
    ///
    /// - Parameter application: The application that is copied.
    private func openTheCopy(of application: MackeepApplication) {
        let copy: ApplicationCreatorModel = ApplicationCreatorModel(
            directory: model.customAppsDirectory,
            source: application
        )
        copy.displayName = L10n.string("editor.copyName", application.displayName)
        sheet = .creator(copy)
    }

    /// The list of the applications.
    private func list(_ visible: [MackeepApplication]) -> some View {
        List(selection: $model.selection) {
            if visible.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text(L10n.string("applications.list.empty"))
                    } icon: {
                        Image(systemName: "square.grid.2x2")
                    }
                } description: {
                    Text(L10n.string("applications.list.empty.hint"))
                }
                .listRowSeparator(.hidden)
            }

            ForEach(visible) { application in
                ApplicationRow(application: application, model: model) {
                    edit(application)
                }
                .tag(application.name)
                .listRowSeparator(.hidden)
                .contextMenu {
                    Button(L10n.string("backup.restore") + "…") {
                        environment.backup.restoreStart = RestoreStart(owner: application.name)
                    }
                    Divider()
                    if application.isCustom {
                        Button(L10n.string("applications.edit")) {
                            edit(application)
                        }
                    }
                    Button(L10n.string("applications.copy")) {
                        model.selection = application.name
                        copySelected()
                    }
                    Button(
                        L10n.string("applications.delete"),
                        role: .destructive
                    ) {
                        model.selection = application.name
                        deleteSelected()
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(theme.panel)
    }

    /// Open the editor of an application.
    ///
    /// The applications of the library cannot be changed, they have to be
    /// copied first.
    ///
    /// - Parameter application: The application.
    private func edit(_ application: MackeepApplication) {
        guard application.isCustom else { return }
        openWindow(value: application.name)
    }
}
