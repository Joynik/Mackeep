import SwiftUI

/// The path policy shared with the command line tool.
struct SecuritySettingsSection: View {
    @Environment(\.workspaceTheme) private var theme
    @Bindable var model: SettingsModel

    var body: some View {
        Section(L10n.string("settings.security.title")) {
            LabeledContent(L10n.string("settings.security.externalPaths")) {
                Toggle("", isOn: $model.allowExternalPaths)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel(L10n.string("settings.security.externalPaths"))
                    .disabled(!model.supportsExternalPaths)
                    .onChange(of: model.allowExternalPaths) {
                        model.save()
                    }
            }
            Text(L10n.string("settings.security.externalPaths.help"))
                .font(.caption)
                .foregroundStyle(theme.muted)
        }
    }

}

struct TerminalLinkRow: View {
    @State private var command = TerminalLink.current.existing
    @State private var failure: String?
    private var installed: Bool {
        let path = Bundle.main.bundleURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")
    }

    var body: some View {
        if let command {
            LabeledContent("mackeep-cli") {
                Text(command.path)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
            let bin = command.deletingLastPathComponent().path
            if bin == TerminalLink.current.directories.first?.path {
                Text("export PATH=\"$HOME/.local/bin:$PATH\"")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        } else if installed {
            LabeledContent("~/.local/bin/mackeep-cli") {
                Button(L10n.string("settings.tool.install")) {
                    do {
                        command = try TerminalLink.current.install()
                        failure = nil
                    } catch {
                        failure = error.localizedDescription
                    }
                }
            }
            if let failure {
                Text(failure).foregroundStyle(.red)
            }
        }
    }
}

/// The language and appearance controls.
struct AppearanceSettingsSection: View {
    @Environment(\.colorScheme) private var scheme
    @Bindable var environment: AppEnvironment

    var body: some View {
        Section(L10n.string("settings.appearance.title")) {
            LabeledContent(L10n.string("settings.appearance.language")) {
                Picker(
                    L10n.string("settings.appearance.language"), selection: $environment.language
                ) {
                    Text(L10n.string("settings.language.system")).tag(AppLanguage.system)
                    Text(L10n.string("settings.language.russian")).tag(AppLanguage.russian)
                    Text(L10n.string("settings.language.english")).tag(AppLanguage.english)
                    Text(L10n.string("settings.language.ukrainian")).tag(AppLanguage.ukrainian)
                    Text(L10n.string("settings.language.spanish")).tag(AppLanguage.spanish)
                    Text(L10n.string("settings.language.german")).tag(AppLanguage.german)
                    Text(L10n.string("settings.language.french")).tag(AppLanguage.french)
                    Text(L10n.string("settings.language.italian")).tag(AppLanguage.italian)
                    Text(L10n.string("settings.language.portuguese")).tag(AppLanguage.portuguese)
                    Text(L10n.string("settings.language.japanese")).tag(AppLanguage.japanese)
                    Text(L10n.string("settings.language.korean")).tag(AppLanguage.korean)
                    Text(L10n.string("settings.language.chinese")).tag(AppLanguage.chinese)
                }
                .workspacePicker()
            }

            LabeledContent(L10n.string("settings.appearance.theme")) {
                let themeTitle = L10n.string("settings.appearance.theme")
                Picker(themeTitle, selection: $environment.appearance) {
                    Text(L10n.string("settings.theme.system")).tag(AppAppearance.system)
                    Text(L10n.string("settings.theme.light")).tag(AppAppearance.light)
                    Text(L10n.string("settings.theme.dark")).tag(AppAppearance.dark)
                }
                .workspacePicker()
            }
            let dark = (environment.appearance.colorScheme ?? scheme) == .dark
            let palette = dark ? $environment.darkPalette : $environment.lightPalette
            LabeledContent(L10n.string("settings.appearance.palette")) {
                HStack(spacing: 10) {
                    ForEach(WorkspacePalette.allCases.filter { $0.isDark == dark }) { option in
                        let colors = option.colors
                        let selected = option == palette.wrappedValue
                        let name = option.title
                        Button {
                            palette.wrappedValue = option
                        } label: {
                            HStack(spacing: 0) {
                                colors.panel.frame(width: 13)
                                colors.canvas.overlay {
                                    Circle().fill(colors.link).frame(width: 9, height: 9)
                                }
                            }.frame(width: 44, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5).strokeBorder(
                                        selected ? colors.link : colors.outline,
                                        lineWidth: selected ? 2 : 1)
                                }
                        }.buttonStyle(.plain)
                            .help(name).accessibilityLabel(name)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Text(palette.wrappedValue.title)
                        .frame(minWidth: 84, alignment: .leading)
                }
            }
        }
    }

}

/// The optional project list visibility.
struct ProjectsSettingsSection: View {
    @Environment(\.workspaceTheme) private var theme
    @Bindable var model: SettingsModel

    var body: some View {
        Section(L10n.string("section.projects.title")) {
            LabeledContent(L10n.string("projects.settings.enabled")) {
                Toggle("", isOn: $model.projectsEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel(L10n.string("projects.settings.enabled"))
                    .onChange(of: model.projectsEnabled) { model.save() }
            }
            Text(L10n.string("projects.settings.help"))
                .font(.caption)
                .foregroundStyle(theme.muted)
        }
    }
}

struct StorageStatus: View {
    let model: SettingsModel

    var body: some View {
        if model.checkingStorage {
            ProgressView().controlSize(.small)
        } else {
            Label(
                L10n.string(
                    model.storageAvailable ? "settings.storage.yes" : "settings.storage.no"),
                systemImage: model.storageAvailable ? "checkmark.circle.fill" : "xmark.circle.fill"
            ).foregroundStyle(model.storageAvailable ? .green : .orange)
        }
    }
}
