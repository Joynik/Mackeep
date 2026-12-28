import SwiftUI

/// The root view of the application, with its three sections.
struct RootView: View {
    @Environment(\.workspaceTheme) private var theme
    @Environment(AppEnvironment.self) private var environment

    /// The section that is shown.
    @State private var selection: SidebarSection? = .applications

    @FocusState private var focusedSection: SidebarSection?
    @State private var showsOnboarding = false

    var body: some View {
        NavigationSplitView {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(
                        SidebarSection.allCases.filter {
                            $0 != .projects || environment.settings.projectsEnabled
                        }
                    ) { section in
                        Button {
                            selection = section
                            focusedSection = section
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: section.systemImage).frame(width: 18)
                                    .foregroundStyle(theme.link)
                                Text(section.title).font(.body.weight(.medium))
                            }.padding(.horizontal, 11).frame(
                                maxWidth: .infinity, minHeight: 38, alignment: .leading
                            )
                            .selectionSurface(selection == section)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .focusEffectDisabled()
                            .focused($focusedSection, equals: section)
                            .overlay {
                                if focusedSection == section && focusedSection != selection {
                                    RoundedRectangle(cornerRadius: 9).strokeBorder(
                                        theme.link.opacity(0.6)
                                    )
                                    .allowsHitTesting(false)
                                }
                            }
                            .accessibilityIdentifier("sidebar." + section.rawValue)
                            .accessibilityAddTraits(selection == section ? .isSelected : [])
                    }
                }.padding(.horizontal, 12)
            }
            .background(WorkspaceRail())
            .safeAreaInset(edge: .top) {
                HStack(spacing: 8) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable().frame(width: 40, height: 40)
                    Text("Mackeep").font(.title2.weight(.semibold))
                    Spacer()
                }.padding(.horizontal, 16).padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                if let volume = environment.settings.volume { VolumeSummary(volume: volume) }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 212, max: 300)
        } detail: {
            Group {
                if environment.settings.isToolSupported {
                    switch selection ?? .applications {
                    case .applications:
                        applications.disabled(environment.backup.isRunning)
                    case .projects:
                        ProjectsView(model: environment.projects)
                            .disabled(environment.backup.isRunning)
                    case .backup:
                        BackupView(model: environment.backup)
                    case .settings:
                        SettingsView(model: environment.settings)
                            .disabled(environment.backup.isRunning)
                    }
                } else {
                    ToolCompatibilityView(model: environment.settings)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).workspaceCanvas()
        }
        .tint(theme.accent)
        .toolbar {
            if selection == .applications || selection == .projects {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        selection = .backup
                    } label: {
                        Label(
                            L10n.string("backup.command.backup"),
                            systemImage: "clock.arrow.circlepath")
                    }.labelStyle(.titleAndIcon).buttonStyle(WorkspaceButton(primary: true))
                }
            }
        }
        .task(id: environment.settings.isToolSupported) {
            if environment.settings.isToolSupported {
                environment.settings.load()
                environment.applications.load()
            }
        }
        .task(id: environment.settings.projectsEnabled && environment.settings.isToolSupported) {
            if environment.settings.projectsEnabled && environment.settings.isToolSupported {
                await environment.projects.load()
            }
        }
        .onChange(of: environment.backup.restoreStart?.id) { _, id in
            if id != nil { selection = .backup }
        }
        .onChange(of: selection) { _, newValue in
            if focusedSection != nil { focusedSection = newValue }
        }
        .onChange(of: environment.settings.projectsEnabled) { _, enabled in
            if !enabled, selection == .projects { selection = .applications }
        }
        .sheet(isPresented: $showsOnboarding) {
            OnboardingView(
                settings: environment.settings,
                applications: environment.applications
            )
        }
        .onChange(of: environment.settings.isToolSupported, initial: true) { _, supported in
            if supported, !environment.hasSeenOnboarding {
                environment.hasSeenOnboarding = true
                showsOnboarding = true
            }
        }
    }

    /// The list of the applications and their details.
    private var applications: some View {
        WorkspaceSplit {
            ApplicationsView(model: environment.applications)
        } detail: {
            detail

        }
    }

    /// The details of the selected application.
    @ViewBuilder
    private var detail: some View {
        if let application: MackeepApplication = environment.applications.selectedApplication {
            ApplicationDetailView(
                application: application,
                model: environment.applications
            ).id(application.name)
        } else {
            ContentUnavailableView {
                Label {
                    Text(L10n.string("applications.detail.title"))
                } icon: {
                    Image(systemName: "square.grid.2x2")
                }
            } description: {
                Text(L10n.string("applications.detail.placeholder"))
            }
        }
    }
}

/// The sections of the sidebar.
enum SidebarSection: String, CaseIterable, Identifiable {
    case applications
    case projects
    case backup
    case settings

    var id: String { rawValue }

    /// The title of the section.
    var title: String {
        switch self {
        case .projects: L10n.string("section.projects.title")
        case .applications: L10n.string("section.applications.title")
        case .backup: L10n.string("section.backup.shortTitle")
        case .settings: L10n.string("section.settings.title")
        }
    }

    /// The symbol of the section.
    var systemImage: String {
        switch self {
        case .projects: "folder"
        case .applications: "square.grid.2x2"
        case .backup: "arrow.triangle.2.circlepath"
        case .settings: "gearshape"
        }
    }
}
